#!/usr/bin/env python3
"""Bind three Genesis-derived overhead selection diagrams to exact PC pages.

No menu, simulation, source-game or model writes. The complete original page
identity and every nonzero INFO sprite pixel are checked independently.
"""
import argparse
import hashlib
import io
import json
from pathlib import Path
from PIL import Image
import sys
ROOT_FOR_IMPORT = Path(__file__).resolve().parents[1]
if str(ROOT_FOR_IMPORT) not in sys.path: sys.path.insert(0, str(ROOT_FOR_IMPORT))
from tools.build_pc_frontend_catalog import PALETTE
from tools.capture_pc_session import INFORMATION_PAGES
from tools.extract_pc_portraits import verify_loaded
from tools.inspect_scenarios import decode_resource
from tools.pc_bitmaps import decode_bitmaps
from tools.source_guard import inside_source

ROOT = Path(__file__).resolve().parents[1]
PLACEMENTS = [('coax', 3, 124), ('cannon', 5, 125), ('smoke', 7, 125)]
INFO_BMP_SHA256 = '3cdf0c2dcadc387215a1bf4251ceb046820db6439ffcce419a9de2b61bcceff2'
GENESIS_DONOR_PINS = {
    'local-art/genesis/source/crew-information-original.png': '766fa75a68a6cf02a5ce2b1442a6b559c9a239856cc30b1152e913eebf31d632',
    'local-art/genesis/source/info-v1/ammo-ax-screen.png': 'efc9d9d193587a2c9b5544ba16d52fb33b5d65a9057e25adf4052a9c634bfef3',
    'local-art/genesis/source/info-v1/ammo-heat-screen.png': '071be5ca026a06656617b073a3938ea4b41c4675b06904a8284ad1d6a5edcaa4',
    'local-art/genesis/source/info-v1/ammo-sabot-screen.png': '21db23547ca00c3ded8e61b7cd16a16b640994dea514a3dc2775a2b5b0d13062',
    'local-art/genesis/source/info-v1/weapon-coax-screen.png': 'a57846ca48fc8a84c4e5078fb51b911e52e2efc7b958a8574eef8bc1165ecd56',
    'local-art/genesis/source/info-v1/weapon-cannon-screen.png': 'aec19bc5aea28b74748d84a3a9dd500c071b3a35f02d9440314fddc243f1c9fd',
    'local-art/genesis/source/info-v1/weapon-smoke-screen.png': 'c1c28b646c09d95018420813c0a0cfcd3de9a4a3f37ed123345143fef47a2cc3',
}

def _authored_caption_polys(word):
    """Author clean 5-unit-tall geometric display outlines for the embedded
    ABRAMS / M1A1 / OverheadM1A1 captions (flat-top vertical M stems with no
    needle spikes, clean straight R leg with no hanging step)."""
    from tools.pc_font_optical import normalize, rect, stroke
    w = (1.0, 1.0)
    out_p = []
    def add(polys, box):
        out_p.extend(normalize(polys, box, 5))
    if word == 'ABRAMS':
        add(stroke([(0.5, 5.0), (0.5, 0.5), (7.5, 0.5), (7.5, 5.0)], w) + [rect(0, 2, 8, 1)], (0, 0, 8, 5))
        add(stroke([(9.5, 0.5), (15.6, 0.5), (16.5, 1.2), (16.5, 3.8), (15.6, 4.5), (9.5, 4.5)], w, closed=True)
            + [rect(9, 2, 8, 1)], (9, 0, 8, 5))
        add([rect(18, 0, 1, 5)]
            + stroke([(18.5, 0.5), (24.6, 0.5), (25.5, 1.2), (25.5, 2.5), (18.5, 2.5)], w)
            + stroke([(22.2, 2.65), (25.4, 5.0)], (1.25, 1.0), caps=(0.0, 1.0)), (18, 0, 8, 5))
        add(stroke([(27.5, 5.0), (27.5, 0.5), (34.5, 0.5), (34.5, 5.0)], w) + [rect(27, 2, 8, 1)], (27, 0, 8, 5))
        add([rect(36, 0, 1, 5), rect(43, 0, 1, 5)]
            + stroke([(36.5, 0.15), (40.0, 3.15), (43.5, 0.15)], (1.05, 0.95), caps=(0.8, 0.8)), (36, 0, 8, 5))
        add(stroke([(53.0, 0.5), (46.4, 0.5), (45.5, 1.2), (45.5, 2.5), (52.5, 2.5), (52.5, 3.8), (51.6, 4.5), (45.0, 4.5)], w), (45, 0, 8, 5))
        return [[list(pt) for pt in poly] for poly in out_p]
    if word == 'M1A1':
        add([rect(0, 0, 1, 5), rect(7, 0, 1, 5)]
            + stroke([(0.5, 0.15), (4.0, 3.15), (7.5, 0.15)], (1.05, 0.95), caps=(0.8, 0.8)), (0, 0, 8, 5))
        add([rect(11, 0, 1, 5)], (11, 0, 1, 5))
        add(stroke([(15.5, 5.0), (15.5, 1.2), (16.4, 0.5), (18.6, 0.5), (19.5, 1.2), (19.5, 5.0)], w) + [rect(15, 2, 5, 1)], (15, 0, 5, 5))
        add([rect(23, 0, 1, 5)], (23, 0, 1, 5))
        return [[list(pt) for pt in poly] for poly in out_p]
    if word == 'OverheadM1A1':
        add([rect(0, 0, 1, 5), rect(7, 0, 1, 5)]
            + stroke([(0.5, 0.15), (4.0, 3.15), (7.5, 0.15)], (1.05, 0.95), caps=(0.8, 0.8)), (0, 0, 8, 5))
        for x1 in (11, 23):
            add([rect(x1 + 1, 0, 1, 5), rect(x1, 4, 3, 1), [(x1, 1.2), (x1 + 1, 0), (x1 + 1, 1.5)]], (x1, 0, 3, 5))
        add(stroke([(16.5, 5.0), (16.5, 1.2), (17.4, 0.5), (19.6, 0.5), (20.5, 1.2), (20.5, 5.0)], w) + [rect(16, 2, 5, 1)], (16, 0, 5, 5))
        return [[list(pt) for pt in poly] for poly in out_p]
    return None


def vector_face(mask,w,h,path,word,*,write=False):
    from fontTools.fontBuilder import FontBuilder
    from fontTools.pens.ttGlyphPen import TTGlyphPen
    from tools.build_pc_outline_fonts import contours, simplify, point_in_polygon
    authored = _authored_caption_polys(word)
    if authored is not None:
        polys = authored
    else:
        polys=[[list(point) for point in simplify(p,'CAPTION',ord('M'))] for p in contours(mask,w,h)]
        for i,ink in enumerate(mask):
            values=[point_in_polygon((i%w+.5,i//w+.5),p) for p in polys]
            if None not in values and (sum(values)%2==1)!=bool(ink):raise ValueError('caption contour changed source cell')
    glyphs={};pen=TTGlyphPen(None);glyphs['.notdef']=pen.glyph();pen=TTGlyphPen(None)
    for polygon in polys:
        points=[(a*1536/h,(h-b)*1536/h) for a,b in polygon];pen.moveTo(points[0])
        for point in points[1:]:pen.lineTo(point)
        pen.closePath()
    glyphs['caption']=pen.glyph();fb=FontBuilder(1536,isTTF=True);fb.setupGlyphOrder(['.notdef','caption']);fb.setupCharacterMap({65:'caption'});fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics({'.notdef':(round(w/h*1536),0),'caption':(round(w/h*1536),0)})
    fb.setupHorizontalHeader(ascent=1536,descent=0,lineGap=0);fb.setupOS2(sTypoAscender=1536,sTypoDescender=0,sTypoLineGap=0,usWinAscent=1536,usWinDescent=0)
    fb.setupNameTable({'familyName':'Abrams embedded '+word,'styleName':'Regular','uniqueFontIdentifier':'Abrams embedded '+word+' v1','fullName':'Abrams embedded '+word,'psName':'AbramsEmbedded'+word});fb.setupPost();fb.setupMaxp();fb.font['head'].created=fb.font['head'].modified=3862857600;fb.font.recalcTimestamp=False
    buf = io.BytesIO()
    fb.save(buf)
    raw = buf.getvalue()
    if write and path is not None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
    return polys, raw

def _verify_page_175(image, name):
    if image.size != (320, 200):
        raise ValueError(f'PC page size differs: {name}')
    fingerprint = hashlib.sha256(image.crop((0, 0, 320, 175)).tobytes()).hexdigest()
    if fingerprint != INFORMATION_PAGES[name]:
        raise ValueError(f'PC page 175-row identity differs: {name}')
    return fingerprint

def crew_captions(root, *, font_dir=None):
    """Optical contour cleanup of the two original embedded Genesis captions."""
    crew_path = root/'artifacts/pc-information-baseline-02/crew.png'
    source=Image.open(crew_path).convert('RGB')
    _verify_page_175(source, 'crew')
    genesis_rel = 'local-art/genesis/source/crew-information-original.png'
    genesis_path = root/genesis_rel
    if sha(genesis_path) != GENESIS_DONOR_PINS[genesis_rel]:
        raise ValueError('Genesis crew donor differs')
    genesis=Image.open(genesis_path).convert('RGB')
    captions=[]
    out = font_dir if font_dir is not None else (root/'local-art/genesis/remastered/information-completion-v1')
    for name,word,rect in [('abrams','ABRAMS',[72,64,53,5]),('m1a1','M1A1',[72,75,24,5])]:
        x,y,w,h=rect
        mask=[]
        for dy in range(h):
            for dx in range(w):
                pc=source.getpixel((x+dx,y+dy));md=genesis.getpixel((x+dx-4,y+dy+6))
                if pc not in [(0,0,0),(255,255,255)] or md!=((172,170,172) if pc==(255,255,255) else (0,0,0)):
                    raise ValueError('embedded caption source correspondence differs')
                mask.append(int(pc==(255,255,255)))
        path=out/(name+'-caption-v1.ttf')
        polys, raw = vector_face(mask,w,h,path,word,write=font_dir is not None)
        captions.append({'text':word,'rect':rect,'art':'information-completion-v1/'+path.name,'art_sha256':hashlib.sha256(raw).hexdigest(),'mask':mask,'contours':polys,'foreground':[172,170,172],'background':[0,0,0],'glyph':'A'})
    return captions

def overhead_captions(root, *, font_dir=None):
    """Genesis embedded M1A1 forms, with PC forms retained for Original text."""
    rows=[]
    for name,index,x in PLACEMENTS:
        donor_rel = 'local-art/genesis/source/info-v1/weapon-'+name+'-screen.png'
        donor=root/donor_rel
        if sha(donor) != GENESIS_DONOR_PINS[donor_rel]:
            raise ValueError('Genesis weapon donor differs: '+name)
        genesis=Image.open(donor).convert('RGB')
        pixels=list(genesis.crop((139,19,165,24)).getdata())
        if set(pixels)!={(238,238,238),(65,68,238)}:raise ValueError('Genesis embedded overhead label differs')
        mask=[int(c==(238,238,238)) for c in pixels]
        pc=Image.open(root/'artifacts/pc-information-baseline-02'/(name+'.png')).convert('RGB')
        _verify_page_175(pc, name)
        original=list(pc.crop((x+3,25,x+28,30)).getdata())
        if set(original)!={(255,255,255),(85,85,255)}:raise ValueError('PC embedded overhead label differs')
        image=Image.open(root/'local-art/genesis/remastered/information-completion-v1'/(name+'-topdown-v1.png')).convert('RGB')
        background=list(image.getpixel((150,150)))
        rows.append((name, x, mask, original, background, donor))
    if any(r[2]!=rows[0][2] for r in rows):raise ValueError('Genesis labels differ')
    out = font_dir if font_dir is not None else (root/'local-art/genesis/remastered/information-completion-v1')
    path=out/'overhead-m1a1-caption-v1.ttf'
    polys, raw = vector_face(rows[0][2],26,5,path,'OverheadM1A1',write=font_dir is not None)
    art_sha = hashlib.sha256(raw).hexdigest()
    captions=[]
    for name, x, mask, original, background, donor in rows:
        captions.append({'page':name,'text':'M1A1','rect':[x+3,25,26,5],
            'clear_rect':[x+1,24,34,9],'original_rect':[x+3,25,25,5],
            'original_mask':[int(c==(255,255,255)) for c in original],
            'art':'information-completion-v1/'+path.name,'art_sha256':art_sha,
            'mask':mask,'contours':polys,'foreground':[238,238,238],
            'background':background,'glyph':'A','donor':str(donor.relative_to(root)),
            'donor_sha256':sha(donor),'donor_rect':[139,19,26,5]})
    return captions

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def observed_crew_frames(root):
    report_path=root/'artifacts/finish-20260928/crew-footer-native/report.json'
    report=json.loads(report_path.read_text())
    original=Image.open(root/'artifacts/pc-information-baseline-02/crew.png').convert('RGB')
    pins=[]
    for sample in report['samples']:
        image=Image.open(report_path.parent/sample['image']).convert('RGB')
        raw=image.tobytes()
        pin=hashlib.sha256(raw).hexdigest()
        if pin!=sample['rgb_sha256'] or hashlib.sha256(raw[:320*175*3]).hexdigest()!=INFORMATION_PAGES['crew']:
            raise ValueError('crew capture fingerprint differs')
        for y in range(175,200):
            for x in range(320):
                if image.getpixel((x,y))!=original.getpixel((x,y)) and not (y==175 and 10<=x<310):
                    raise ValueError('crew footer contains more than animated menu seam')
        if pin not in pins:pins.append(pin)
    return {'full_rgb_sha256':pins,'capture':str(report_path.relative_to(root)),
            'capture_sha256':sha(report_path),'difference_bounds':[10,175,300,1]}

def build(root=ROOT, *, font_dir=None):
    info_path = root/'GAME/INFO.BMP'
    if sha(info_path) != INFO_BMP_SHA256:
        raise ValueError('Original INFO.BMP differs from pinned hash')
    capture = root/'artifacts/pc-information-baseline-02'
    baseline_report = json.loads((capture/'report.json').read_text())
    if not baseline_report.get('checks') or not all(baseline_report['checks'].values()):
        raise ValueError('PC information baseline report failed checks')
    sprites = decode_bitmaps(decode_resource(info_path.read_bytes()))
    receipt = json.loads((root/'local-art/genesis/source/information-completion-v1/manifest.json').read_text())
    entries = []
    for name, index, x in PLACEMENTS:
        source = Image.open(capture/(name+'.png')).convert('RGB')
        fingerprint = _verify_page_175(source, name)
        sprite = sprites[index]
        count = 0
        for i,c in enumerate(sprite['pixels']):
            if not c: continue
            if source.getpixel((x+i%sprite['width'],22+i//sprite['width'])) != PALETTE[c]:
                raise ValueError('PC topdown sprite placement differs: '+name)
            count += 1
        donor = next(a for a in receipt['assets'] if a['name']==name)
        for field,pin in [('source','source_sha256'),('file','sha256')]:
            if sha(root/donor[field]) != donor[pin]: raise ValueError('Genesis donor differs: '+name)
        original = Image.open(root/donor['source']).convert('RGB')
        crop = Image.open(root/donor['file']).convert('RGB')
        if original.crop(donor['crop_xyxy']).tobytes()!=crop.tobytes(): raise ValueError('donor crop differs')
        art='information-completion-v1/'+name+'-topdown-v1.png'
        path=root/'local-art/genesis/remastered'/art
        with Image.open(path) as image: size=list(image.size)
        entries.append({'name':name,'rgb_sha256':fingerprint,
                        'layer':{'name':name+'-topdown','rect':[x,22,sprite['width'],sprite['height']],
                                 'art':art,'art_sha256':sha(path),'size':size,'fit':'stretch','frame_rgb':None},
                        'source_sprite':index,'source_pixels_checked':count,
                        'loaded_source_proof':verify_loaded((capture/(name+'.bin')).read_bytes(),sprite),
                        'genesis_donor':donor})
    frames=[]
    for name in ['ax','heat','sabot','coax','cannon','smoke']:
        donor_rel = 'local-art/genesis/source/info-v1/'+(('ammo-' if name in ['ax','heat','sabot'] else 'weapon-')+name+'-screen.png')
        donor=root/donor_rel
        if sha(donor) != GENESIS_DONOR_PINS[donor_rel]:
            raise ValueError('Genesis surround donor differs: '+name)
        image=Image.open(donor).convert('RGB')
        if any(image.getpixel((x,y))!=(0,0,0) for y in range(200) for x in range(8)):
            raise ValueError('Genesis outer background differs: '+name)
        footers=[]
        for suffix in ['', '-wait']:
            source=Image.open(capture/(name+suffix+'.png')).convert('RGB')
            _verify_page_175(source, name)
            pin=hashlib.sha256(source.crop((0,175,320,200)).tobytes()).hexdigest()
            if pin not in footers: footers.append(pin)
        # Remove the PC outer bevel and green outer/title box, matching the
        # Genesis black surround. Illustration layers draw above this backdrop;
        # their existing authorized rectangles remain complete.
        frames.append({'name':name,'rgb_sha256':INFORMATION_PAGES[name],
                       'rects':[[0,0,320,10],[0,10,10,165],[310,10,10,165],[10,19,300,1]],
                       'footer_rect':[0,175,320,25],'footer_sha256':footers,
                       'donor':str(donor.relative_to(root)),'donor_sha256':sha(donor),
                       'background_rgb':[0,0,0]})
    return {'schema':1,'crew_frames':observed_crew_frames(root),'entries':entries,'frames':frames,'crew_captions':crew_captions(root,font_dir=font_dir),'overhead_captions':overhead_captions(root,font_dir=font_dir),'scope':'Three overhead selection diagrams, five Genesis-derived embedded caption contours and six Genesis-black outer page surrounds. Every visible PC value remains source-owned. Footer replacement additionally requires an exact observed footer hash; unknown footer bytes remain original.'}

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT/'local-art/pc-information-completion-v1/information.json')
    parser.add_argument('--font-dir', type=Path, default=ROOT/'local-art/genesis/remastered/information-completion-v1')
    args = parser.parse_args()
    if inside_source(args.output, ROOT) or inside_source(args.font_dir, ROOT):
        raise ValueError('output must be outside original game sources')
    data = build(ROOT, font_dir=args.font_dir)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(data,indent=2)+'\n')
    print(sha(args.output))

if __name__=='__main__': main()
