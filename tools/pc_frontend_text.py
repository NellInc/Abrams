"""Observe original START/BRIEF/END font draws, never author menu state.

Profiles are derived from pinned executables. Completed source glyphs must match
an entire presented RGB rectangle. No OCR, guest writes or inferred menu values.
"""
import base64
import ctypes as C
import hashlib
import io
import struct
from collections import OrderedDict
from pathlib import Path
try:
    from PIL import Image
except ModuleNotFoundError as _pil_error:
    if _pil_error.name != 'PIL': raise
    Image = None
try:
    from tools.pc_live_state import active_program
    from tools.pc_text_trace import TextRuns
    from tools.unpack_pc_executables import unpack
    from tools.pc_bitmaps import decode_bitmaps,read_ega_bitmap
    from tools.pc_pixel_bytes import bgrx_rect_rgb
    from tools.inspect_scenarios import decode_resource
    from tools.pc_frontend_scene import FrontendScene
except ModuleNotFoundError as error:
    if error.name != 'tools': raise
    from pc_live_state import active_program
    from pc_text_trace import TextRuns
    from unpack_pc_executables import unpack
    from pc_bitmaps import decode_bitmaps,read_ega_bitmap
    from pc_pixel_bytes import bgrx_rect_rgb
    from inspect_scenarios import decode_resource
    from pc_frontend_scene import FrontendScene

ROOT = Path(__file__).resolve().parents[1]
CALLBACK = C.CFUNCTYPE(None,C.c_uint32,C.POINTER(C.c_uint16),C.c_void_p,C.c_uint32,C.c_uint32)
# DS, wrapper segment/IP, driver segment/IP, foreground field, source SHA.
PROFILES = {
    'START':(0x1505,0x760,0x212,0xb5a,0x60,0x2648,'a6fd07ae3df4f61806852d92c0c50354b7f7afccee10da88710ef0bc3361ca6a'),
    'BRIEF':(0xc71,0x3c7,0x212,0x6e7,0x5c,0x894,'11565943351af89d069595864d26728c866ffa30cb09e66a1765c571978a7c92'),
    'END':(0xd22,0x477,0x20e,0x798,0x5c,0x637c,'82ab4efab14dfdfd6d9d0c6c8276e2c2187dbe4e6f8f09cc9fc0fa6267ad0c40')}

CURSOR_SHA='a7b6148ea54b389b1385c0932d8d9c6ae071cec5edbec75c8e13f1ae17bb6495'

def cursor_cells(cursor):
    if not cursor:return set()
    x,y,w,h=cursor['rect']
    return {(x+i%w,y+i//w) for i,c in enumerate(base64.b64decode(cursor['indices'])) if c}

RUN_MEMO_LIMIT = 512

def cell_colours_by_pixel(raw,ink,x,y,w,h,cell,i,covered):
    """Exact per-pixel classification, used only where a cursor covers the cell."""
    colours=[set(),set()]
    for dy in range(h):
        for dx in range(cell):
            if (x+i*cell+dx,y+dy) in covered:continue
            start=((y+dy)*320+x+i*cell+dx)*4
            colours[ink[dy*w+i*cell+dx]].add(struct.unpack_from('<I',raw,start)[0]&0xffffff)
    return colours

def cell_colours_by_row(planes,ink,x,y,w,h,cell,i):
    """The same uniform-colour test, comparing whole rows of each colour plane.

    Returns the per-ink colour sets the per-pixel scan would build when each set
    holds at most one colour, else None (the cell cannot match).
    """
    rows=[ink[dy*w+i*cell:dy*w+i*cell+cell] for dy in range(h)]
    joined=b''.join(rows)
    if joined.translate(None,b'\0\1'):raise ValueError('invalid source glyph ink')
    first=[joined.find(0),joined.find(1)]
    origin=y*320+x+i*cell
    colours=[None,None]
    for bit,at in enumerate(first):
        if at>=0:
            index=origin+(at//cell)*320+at%cell
            colours[bit]=tuple(plane[index] for plane in planes)
    if colours[0] is None:return None
    for c,plane in enumerate(planes):
        table=bytes((colours[0][c],(colours[1] or colours[0])[c]))+bytes(254)
        for dy,row in enumerate(rows):
            at=origin+dy*320
            if plane[at:at+cell]!=row.translate(table):return None
    pack=lambda rgb:(rgb[0]<<16)|(rgb[1]<<8)|rgb[2]
    return [{pack(colours[0])},{pack(colours[1])} if colours[1] else set()]

def classify_candidate(item,ink,raw,planes,covered,palette_by_color):
    x,y,w,h=item['rect'];cell=item['cell_size'][0];groups=[]
    cx,cy,cw,ch=covered[1] if covered else (0,0,0,0)
    for i,char in enumerate(item['text']):
        if covered and x+i*cell<cx+cw and cx<x+(i+1)*cell and y<cy+ch and cy<y+h:
            colours=cell_colours_by_pixel(raw,ink,x,y,w,h,cell,i,covered[0])
        else:
            colours=cell_colours_by_row(planes,ink,x,y,w,h,cell,i)
            if colours is None:continue
        if len(colours[0])==1 and not colours[1]:
            bg=next(iter(colours[0]))
            bg_rgb=[bg>>16,(bg>>8)&255,bg&255]
            if groups and groups[-1]['rect'][0]+groups[-1]['rect'][2]==x+i*cell and groups[-1]['uniform_background_rgb']==bg_rgb:
                groups[-1]['text']+=char;groups[-1]['rect'][2]+=cell
            continue
        if len(colours[0])!=1 or len(colours[1])!=1:continue
        bg=next(iter(colours[0]));fg=next(iter(colours[1]))
        if bg==fg or fg not in palette_by_color:continue
        value=item|{'text':char,'rect':[x+i*cell,y,cell,h],
            'foreground':palette_by_color[fg],
            'uniform_background_rgb':[bg>>16,(bg>>8)&255,bg&255],
            'basis':'completed original string and exact full current glyph cell; original highlight colours retained'}
        if groups and groups[-1]['rect'][0]+groups[-1]['rect'][2]==value['rect'][0] and all(groups[-1][k]==value[k] for k in ('foreground','uniform_background_rgb')):
            groups[-1]['text']+=char;groups[-1]['rect'][2]+=cell
        else:groups.append(value)
    for value in groups:
        crop=bgrx_rect_rgb(raw,320,200,value['rect'])
        value['pixel_sha256']=hashlib.sha256(crop).hexdigest()
    return groups

def visible_runs(candidates,raw,width,height,palette,cursor=None,memo=None):
    """Match complete source cells after original selection-colour inversion.

    Menus invert highlights after drawing their strings. Match the original ink
    mask against two uniform current colours, never infer a word from RAM alone.
    Pixels under a verified opaque cursor are excluded from the comparison, and
    the cursor is composited above the text. Any other pointer or overwrite
    rejects its cell; adjacent intact letters can still draw.

    An optional bounded memo reuses a candidate's result only when the same
    completed candidate, current rectangle bytes, palette and overlapping cursor
    recur, so stale candidates cost one row copy per frame, not a pixel scan.
    """
    if (width,height)!=(320,200) or len(raw)!=320*200*4 or not palette or len(palette)!=16:return []
    found={};covered=cursor_cells(cursor)
    palette_by_color={}
    for index,(red,green,blue) in enumerate(palette):
        palette_by_color.setdefault((red<<16)|(green<<8)|blue,index)
    palette_key=tuple(map(tuple,palette));planes=None
    cursor_rect=cursor['rect'] if cursor else None
    for item,pixels,ink in candidates:
        x,y,w,h=item['rect']
        overlap=bool(cursor_rect) and x<cursor_rect[0]+cursor_rect[2] and cursor_rect[0]<x+w and y<cursor_rect[1]+cursor_rect[3] and cursor_rect[1]<y+h
        cursor_key=(tuple(cursor_rect),cursor['indices']) if overlap else None
        crop=b''.join(raw[((y+dy)*320+x)*4:((y+dy)*320+x+w)*4] for dy in range(h))
        key=(item['draw_sequence'],tuple(item['rect']))
        cached=memo.get(key) if memo is not None else None
        if cached and cached[0] is item and cached[1:4]==(crop,palette_key,cursor_key):
            memo.move_to_end(key)
            groups=[dict(value,rect=list(value['rect'])) for value in cached[4]]
        else:
            if planes is None:planes=(bytes(raw[2::4]),bytes(raw[1::4]),bytes(raw[0::4]))
            groups=classify_candidate(item,ink,raw,planes,(covered,cursor_rect) if overlap else None,palette_by_color)
            if memo is not None:
                memo[key]=(item,crop,palette_key,cursor_key,[dict(value,rect=list(value['rect'])) for value in groups])
                memo.move_to_end(key)
                while len(memo)>RUN_MEMO_LIMIT:memo.popitem(last=False)
        for value in groups:
            key=(tuple(value['rect']),value['font_sha256'],value['text'])
            if key not in found or value['draw_sequence']>found[key]['draw_sequence']:found[key]=value
    return sorted(found.values(),key=lambda r:r['draw_sequence'])

class FrontendSources:
    def __init__(self, directory=ROOT/'GAME'):
        directory = Path(directory)
        self.directory = directory
        self.profiles={}
        raw=(directory/'CURSOR.BMP').read_bytes()
        if hashlib.sha256(raw).hexdigest()!=CURSOR_SHA:raise ValueError('unsupported original cursor')
        self.cursor=decode_bitmaps(decode_resource(raw))[0]
        for name,values in PROFILES.items():
            ds,wrapper,ip,driver,driver_ip,fg,pin=values
            raw=(directory/(name+'.EXE')).read_bytes()
            if hashlib.sha256(raw).hexdigest()!=pin: raise ValueError('unsupported original '+name)
            decoded,meta=unpack(raw)
            relocations={r['load_offset'] for r in meta['relocations']}
            call=struct.pack('<BHH',0x9a,ip,wrapper)
            callers={at+2:'frontend' for at in relocations if decoded[at-3:at+2]==call}
            anchors=[]
            for at,length in [(wrapper*16+ip,80),(driver*16+driver_ip,709),(meta['entry']['ip'],10)]:
                if any(at<=r+delta<at+length for r in relocations for delta in (0,1)):
                    raise ValueError('frontend anchor contains relocation')
                anchors.append((at,decoded[at:at+length]))
            self.profiles[name]={'ds':ds,'wrapper':wrapper,'entry':ip,'driver':driver,
                'driver_ip':driver_ip,'foreground':fg,'callers':callers,'anchors':anchors}

    def match(self, ram, regs):
        program=active_program(ram)
        if not program or program['name'] not in self.profiles:return None
        p=self.profiles[program['name']];load=program['load_segment'];base=load*16
        if regs['ds']!=load+p['ds'] or regs['cs']!=load+p['wrapper']:return None
        if any(ram[base+at:base+at+len(code)]!=code for at,code in p['anchors']):return None
        stack=regs['ss']*16+regs['sp']
        if stack<0 or stack+10>len(ram):return None
        caller,cs=struct.unpack_from('<HH',ram,stack)
        if cs!=load or caller not in p['callers']:return None
        return program,p

    def cursor_position(self,ram):
        program=active_program(ram)
        if not program or program['name']!='START':return None
        ds=(program['load_segment']+self.profiles['START']['ds'])*16
        if ds+0x9a66>len(ram):return None
        x,y=struct.unpack_from('<hh',ram,ds+0x04c4)
        if x<0 or y<0 or x+16>320 or y+15>200:return None
        return (x,y)

    def _cursor_matches(self,raw,palette,x,y):
        if x<0 or y<0 or x+16>320 or y+15>200:return False
        for i,c in enumerate(self.cursor['pixels']):
            if not c:continue
            at=((y+i//16)*320+x+i%16)*4
            if [raw[at+2],raw[at+1],raw[at]]!=palette[c]:return False
        return True

    def visible_cursor(self,ram,raw,palette,fallback_positions=()):
        program=active_program(ram)
        if not program or program['name']!='START' or not palette or len(palette)!=16 or len(raw)!=320*200*4:return None
        ds=(program['load_segment']+self.profiles['START']['ds'])*16
        if ds+0x9a66>len(ram):return None
        descriptor=struct.unpack_from('<H',ram,ds+0x9a64)[0]
        try:loaded=read_ega_bitmap(ram,ds,descriptor)
        except (ValueError,struct.error):return None
        if any(loaded[k]!=self.cursor[k] for k in ('width','height','pixels')) or loaded['opaque']!=[bool(c) for c in self.cursor['pixels']]:return None
        # START double-buffers its menu pages: RAM updates the cursor coordinate
        # several frames before the new page flips into scanout. Check the
        # current RAM coordinate first, then recently observed START coordinates,
        # requiring all 79 opaque cursor pixels to match the presented frame.
        x,y=struct.unpack_from('<hh',ram,ds+0x04c4)
        candidates=[]
        if 0<=x<=304 and 0<=y<=185:candidates.append((x,y))
        for pos in fallback_positions:
            if pos not in candidates:candidates.append(pos)
        for cx,cy in candidates:
            if self._cursor_matches(raw,palette,cx,cy):
                return {'rect':[cx,cy,16,15],'indices':base64.b64encode(bytes(self.cursor['pixels'])).decode(),'source_sha256':CURSOR_SHA}
        return None

class FrontendText:
    def __init__(self, sources=None, game_dir=None):
        self.game_dir = Path(game_dir) if game_dir is not None else (getattr(sources, 'directory', None) or ROOT / 'GAME')
        self.sources=sources or FrontendSources(self.game_dir)
        self.text=None;self.program=None;self.pending=False;self.error=None
        self.scanout=None;self.buffers={};self.presented=None
        self.last_frame={}
        self.callback=CALLBACK(self.observe)
        self.counts=[]
        self.scene=FrontendScene(self.game_dir)
        self.mask_cache=OrderedDict()
        self.run_memo=OrderedDict()
        self.cursor_history=[]

    def _record_cursor(self,ram):
        pos=self.sources.cursor_position(ram) if ram is not None else None
        if pos is None:return
        if pos in self.cursor_history:self.cursor_history.remove(pos)
        self.cursor_history.insert(0,pos)
        if len(self.cursor_history)>8:del self.cursor_history[8:]

    def observe(self,event,registers,data,offset,length):
        try:
            if length and not data:raise ValueError('null native payload')
            raw=C.string_at(data,length) if length else b''
            regs=registers[:12]
        except Exception as error:
            if self.error is None:self.error=error
            return
        self.observe_packet(event,regs,raw,offset)

    def observe_packet(self,event,registers,raw,offset):
        """Consume the exact original callback bytes from a native or Web trace."""
        if self.error is not None:return
        try:
            if 49<=event<=55:
                regs=dict(zip(('ax','bx','cx','dx','si','di','bp','sp','cs','ds','es','ss'),registers[:12]))
                self.scene.observe(event,regs,raw,offset)
                if event==49:self._record_cursor(raw)
                return
            if event==26:
                regs=dict(zip(('ax','bx','cx','dx','si','di','bp','sp','cs','ds','es','ss'),registers[:12]))
                match=self.sources.match(raw,regs)
                self.pending=bool(match)
                if not match:return
                program,p=match
                if program!=self.program:
                    if self.text:self.counts.append(self.text.report())
                    self.program=program;self.text=TextRuns(self.game_dir,p)
                    self.scanout=None;self.buffers.clear();self.presented=None
                    self.scene.clear()
                    self.cursor_history.clear()
                if program['name']=='START':self._record_cursor(raw)
                self.text.begin(raw,regs)
            elif event==27:
                if self.pending:self.text.finish(raw)
                self.pending=False
            elif event==10:
                # Original page copies can carry completed labels to the other
                # page. Every candidate still requires an exact full RGB match.
                candidates=tuple(self.text.pages.values()) if self.text else ()
                self.scanout={'page_offset':offset,'candidates':candidates,
                    'program':self.program,'palette_rgb':[list(raw[i:i+3]) for i in range(0,64,4)] if len(raw)==64 else None}
            elif event==11:
                if offset not in range(3):raise ValueError('invalid frontend framebuffer slot')
                self.buffers[offset]=self.scanout
                self.scanout=None
            elif event==12:
                if offset not in range(3):raise ValueError('invalid frontend framebuffer slot')
                width,height=registers[0],registers[1]
                if not 1<=width<=2048 or not 1<=height<=2048 or len(raw)!=width*height*4:raise ValueError('invalid frontend framebuffer bytes')
                frame=self.buffers.get(offset) or {}
                self.last_frame=frame
                if raw==getattr(self,'_video_hash_raw',None):
                    video_sha=self._video_hash_hex
                else:
                    video_sha=hashlib.sha256(raw).hexdigest()
                    self._video_hash_raw=bytes(raw)
                    self._video_hash_hex=video_sha
                self.presented={'draw_pass':None,'reason':'original frontend text only',
                    'frontend_program':frame.get('program'),'palette_rgb':frame.get('palette_rgb'),
                    'width':width,'height':height,'video_sha256':video_sha}
        except Exception as error:
            if self.error is None:self.error=error  # Keep the root cause, not its cascade.

    def paired_video(self,video,ram=None):
        if self.error:raise self.error
        if not self.presented:return {'draw_pass':None,'reason':'waiting for original frontend text'}
        if video is None:raise ValueError('no framebuffer available')
        raw,w,h,pitch=video
        if (w,h,pitch)!=(self.presented['width'],self.presented['height'],w*4):
            raise ValueError('frontend metadata differs from presented video')
        if raw!=getattr(self,'_video_hash_raw',None):
            if hashlib.sha256(raw).hexdigest()!=self.presented['video_sha256']:
                raise ValueError('frontend metadata differs from presented video')
        elif self._video_hash_hex!=self.presented['video_sha256']:
            raise ValueError('frontend metadata differs from presented video')
        # Classify only requested presentations, using their immutable scanout
        # candidates. Fast-forwarded capture frames never need host font meshes.
        cursor=self.sources.visible_cursor(ram,raw,self.last_frame.get('palette_rgb'),self.cursor_history) if ram is not None else None
        if ram is not None:self._record_cursor(ram)
        runs=visible_runs(self.last_frame.get('candidates',()),raw,w,h,self.last_frame.get('palette_rgb'),cursor,self.run_memo)
        is_start=(self.presented.get('frontend_program') or {}).get('name')=='START'
        drawing=self.scene.paired(raw,self.last_frame.get('palette_rgb'),runs,cursor) if is_start and w==320 and h==200 else None
        cursor_ink=cursor_cells(cursor) if drawing else set()
        excluded=tuple(tuple(r) for r in drawing.get('excluded_rects',())) if drawing else ()
        mask_key=(tuple(drawing['preview_rect']) if drawing else None,
                  excluded,
                  tuple(tuple(run['rect']) for run in runs),tuple(sorted(cursor_ink)))
        mask_png=self.mask_cache.get(mask_key)
        if mask_png is None:
            if Image is None:
                from PIL import Image as image_module
            else:
                image_module = Image
            mask=image_module.new('L',(320,200))
            if drawing:
                mask.paste(255,(0,0,320,200))
                x,y,ww,hh=drawing['preview_rect']
                mask.paste(0,(x,y,x+ww,y+hh))
                for ex,ey,ew,eh in excluded:
                    mask.paste(255,(ex,ey,ex+ew,ey+eh))
                for x,y in cursor_ink:mask.putpixel((x,y),255)
            for run in runs:
                x,y,ww,hh=run['rect'];mask.paste(255,(x,y,x+ww,y+hh))
            stream=io.BytesIO();mask.save(stream,format='PNG',compress_level=1)
            mask_png=base64.b64encode(stream.getvalue()).decode()
            self.mask_cache[mask_key]=mask_png
            if len(self.mask_cache)>32:self.mask_cache.popitem(last=False)
        else:self.mask_cache.move_to_end(mask_key)
        return self.presented|{'draw_pass':drawing,'reason':'pixel-paired START scenery' if drawing else self.presented['reason'],
            'text_runs':runs,'original_cursor':cursor,
            'ui_overlay':{'width':320,'height':200,'mask_png':mask_png}}

    def attach(self,core):
        core.pause_at_frame_end()
        configure=core.core.abrams_frontend_text_configure
        configure.argtypes=[CALLBACK];configure.restype=None
        configure(self.callback)

    def detach(self,core):
        core.pause_at_frame_end(check=False)
        configure=core.core.abrams_trace_configure
        configure.argtypes=[C.c_uint16,CALLBACK];configure.restype=None
        configure(0,CALLBACK())
