"""Optical shaping for the original fixed-cell Abrams faces.

Capital and lowercase centre lines use cohesive regular stroke, bevel, slab
serif, and stencil-bridge constructions within exact original glyph bounding
boxes. Unsupported symbols retain source-guided traces.
"""
from math import hypot


def area(poly):
    return sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(poly,poly[1:]+poly[:1]))/2


def rect(x,y,w,h):
    return [(x,y),(x+w,y),(x+w,y+h),(x,y+h)]


def clip(poly,axis,bound,less):
    out=[]
    if not poly:return out
    a=poly[-1];ain=(a[axis]<=bound if less else a[axis]>=bound)
    for b in poly:
        bin_=(b[axis]<=bound if less else b[axis]>=bound)
        if bin_!=ain:
            t=(bound-a[axis])/(b[axis]-a[axis])
            out.append(tuple(a[k]+t*(b[k]-a[k]) for k in range(2)))
        if bin_:out.append(b)
        a,ain=b,bin_
    return out


def bounds(poly,box):
    x,y,w,h=box
    for axis,bound,less in [(0,x,False),(0,x+w,True),(1,y,False),(1,y+h,True)]:poly=clip(poly,axis,bound,less)
    return poly


def cut(polys,box):
    # Four non-overlapping half-plane regions outside a rectangular stencil slit.
    x,y,w,h=box;out=[]
    for p in polys:
        out += [clip(p,0,x,True),clip(p,0,x+w,False)]
        middle=clip(clip(p,0,x,False),0,x+w,True)
        out += [clip(middle,1,y,True),clip(middle,1,y+h,False)]
    return [p for p in out if len(p)>2 and abs(area(p))>1e-6]


def stroke(points,weight=(1,1),closed=False,caps=(0,0)):
    # Miter joins in the face's contrast space. Widths are perpendicular to
    # the centre line, avoiding the thin diagonals produced by pixel bevels.
    wx,wy=weight
    p=[]
    for x,y in points:
        value=(x/wx,y/wy)
        if not p or value!=p[-1]:p.append(value)
    n=len(p)
    if n<2:return []
    # Extend only exposed outer terminals. The final source-cell clip supplies
    # level cap/baseline cuts without scaling the glyph or thickening its bars.
    if not closed:
        for index,near,amount in [(0,1,caps[0]),(n-1,n-2,caps[1])]:
            if not amount:continue
            x,y=p[index];dx,dy=x-p[near][0],y-p[near][1];length=hypot(dx,dy)
            p[index]=(x+amount*dx/length,y+amount*dy/length)
    def side(sign):
        out=[]
        for i,(x,y) in enumerate(p):
            prev=p[(i-1)%n] if closed or i else p[0]
            nxt=p[(i+1)%n] if closed or i<n-1 else p[-1]
            a=(x-prev[0],y-prev[1]);b=(nxt[0]-x,nxt[1]-y)
            if hypot(*a)==0:a=b
            if hypot(*b)==0:b=a
            a=(a[0]/hypot(*a),a[1]/hypot(*a));b=(b[0]/hypot(*b),b[1]/hypot(*b))
            na=(-a[1],a[0]);nb=(-b[1],b[0]);den=1+a[0]*b[0]+a[1]*b[1]
            if den<1e-5:raise ValueError('reversed stroke')
            dx,dy=(na[0]+nb[0])/den*sign/2,(na[1]+nb[1])/den*sign/2
            # Limit an acute apex to two nominal half-widths; bounds below
            # supply flat cap/baseline terminals rather than needle points.
            length=hypot(dx,dy)
            if length>2:dx,dy=dx*2/length,dy*2/length
            out.append(((x+dx)*wx,(y+dy)*wy))
        return out
    left,right=side(1),side(-1)
    if closed:
        outer,inner=(left,right) if abs(area(left))>abs(area(right)) else (right,left)
        return [outer if area(outer)>0 else outer[::-1],inner if area(inner)<0 else inner[::-1]]
    poly=left+right[::-1]
    return [poly if area(poly)>0 else poly[::-1]]


def normalize(polys,box,height):
    """Clip once, then put the catalog and TrueType on the same design grid."""
    scale=1536/height;result=[]
    for polygon in polys:
        points=[]
        for x,y in bounds(polygon,box):
            point=(round(x*scale)/scale,round(y*scale)/scale)
            if not points or point!=points[-1]:points.append(point)
        if points and points[0]==points[-1]:points.pop()
        if len(points)>2 and abs(area(points))>1e-6:result.append(points)
    return result


def source_classification(p,polys):
    x,y=p;winding=0;distance=1e6
    for poly in polys:
        for a,b in zip(poly,poly[1:]+poly[:1]):
            dx,dy=b[0]-a[0],b[1]-a[1];dd=dx*dx+dy*dy
            if not dd:continue
            t=max(0,min(1,((x-a[0])*dx+(y-a[1])*dy)/dd))
            distance=min(distance,hypot(x-a[0]-t*dx,y-a[1]-t*dy))
            if (a[1]>y)!=(b[1]>y) and x<a[0]+(y-a[1])*dx/dy:winding+=1 if b[1]>a[1] else -1
    return winding!=0,distance

def _line_intersect(p1,p2,p3,p4):
    x1,y1=p1;x2,y2=p2;x3,y3=p3;x4,y4=p4
    den=(x1-x2)*(y3-y4)-(y1-y2)*(x3-x4)
    if abs(den)<1e-9:return None
    t=((x1-x3)*(y3-y4)-(y1-y3)*(x3-x4))/den
    return (x1+t*(x2-x1),y1+t*(y2-y1))


def _on_segment(u,v,s,tol=0.001):
    ux,uy=u;vx,vy=v;sx,sy=s;ex,ey=vx-ux,vy-uy;ee=ex*ex+ey*ey
    if ee<1e-9:return False
    t=((sx-ux)*ex+(sy-uy)*ey)/ee
    return -tol<=t<=1.0+tol


def _dedup_poly(poly):
    clean=[]
    for pt in poly:
        if not clean or hypot(pt[0]-clean[-1][0],pt[1]-clean[-1][1])>1e-5:clean.append(pt)
    if len(clean)>1 and hypot(clean[0][0]-clean[-1][0],clean[0][1]-clean[-1][1])<=1e-5:clean.pop()
    return clean


def _find_stairs(p):
    """Return all alternating unit-edge staircase sub-runs (count >= 2), longest first."""
    n=len(p)
    if n<4:return []
    def delta(j):return (p[(j+1)%n][0]-p[j%n][0],p[(j+1)%n][1]-p[j%n][1])
    def is_unit(d):return (abs(d[0])==1 and d[1]==0) or (d[0]==0 and abs(d[1])==1)
    runs=[]
    for start in range(n):
        a,b=delta(start),delta((start+1)%n)
        if not (is_unit(a) and is_unit(b) and a[0]*b[0]+a[1]*b[1]==0):continue
        max_c=2
        while max_c<n-1 and delta((start+max_c)%n)==(a if max_c%2==0 else b):max_c+=1
        for count in range(max_c,1,-1):
            end_idx=(start+count)%n
            dx,dy=p[end_idx][0]-p[start][0],p[end_idx][1]-p[start][1]
            if dx and dy:runs.append((count,start,end_idx,dx,dy))
    runs.sort(key=lambda t:(-t[0],t[1]))
    return runs


def _is_slab_serif(p,start,count,y0,y1,char,bold):
    if not bold or count!=2 or char not in 'bdfhiklpqr':return False
    n=len(p);pts=[p[(start+k)%n] for k in range(count+1)]
    xs=[pt[0] for pt in pts];ys=[pt[1] for pt in pts]
    if set(ys)=={y0,y0+1}:
        if char in 'bhklipr' and max(xs)<=3:return True
        if char=='d' and min(xs)>=3 and max(xs)<=5:return True
    if set(ys)=={y1-1,y1}:
        if char in 'fhilpr' or (char in 'bk' and max(xs)<=3) or (char=='d' and min(xs)>=5):return True
    return False


def _replace_stair(p,start,count,offset):
    n=len(p);rotated=p[start:]+p[:start]
    begin,end=rotated[0],rotated[count];dx,dy=end[0]-begin[0],end[1]-begin[1]
    length=hypot(dx,dy)
    if length<1e-6:return None
    nx,ny=-dy/length,dx/length
    l1,l2=(begin[0]+nx*offset,begin[1]+ny*offset),(end[0]+nx*offset,end[1]+ny*offset)
    prev,nxt=rotated[-1],rotated[(count+1)%n]
    nb,ne=_line_intersect(l1,l2,prev,begin),_line_intersect(l1,l2,end,nxt)
    if nb is None or ne is None or not (_on_segment(prev,begin,nb) and _on_segment(end,nxt,ne)):return None
    if hypot(nb[0]-ne[0],nb[1]-ne[1])<0.15:return None
    return _dedup_poly([nb,ne]+rotated[count+1:])


def _smooth_diagonal_chain(poly,height):
    if len(poly)<6 or not all(float(x).is_integer() and float(y).is_integer() for x,y in poly):return None
    xs=[pt[0] for pt in poly];ys=[pt[1] for pt in poly]
    x0,x1,y0,y1=min(xs),max(xs),min(ys),max(ys)
    w,bh=int(x1-x0),int(y1-y0)
    if w<2 or bh<2 or abs(w-bh)>1:return None
    cells=[(cx,cy) for cy in range(int(y0),int(y1)) for cx in range(int(x0),int(x1))
           if source_classification((cx+0.5,cy+0.5),[poly])[0]]
    if len(cells)<2 or len(cells)!=w or w!=bh:return None
    if len({cy-cx for cx,cy in cells})==1:
        return normalize(stroke([(x0+0.5,y0+0.5),(x1-0.5,y1-0.5)],weight=(1.0,1.0),caps=(1.2,1.2)),(x0,y0,w,bh),height)
    if len({cx+cy for cx,cy in cells})==1:
        return normalize(stroke([(x1-0.5,y0+0.5),(x0+0.5,y1-0.5)],weight=(1.0,1.0),caps=(1.2,1.2)),(x0,y0,w,bh),height)
    return None


def smooth_source_guided(bits,w,h,original,*,char='',bold=False,ink_clear=0.22,blank_clear=0.07):
    """Straighten pixel staircases and bevel curved corners while strictly
    preserving source bounds, positive contour areas, slab serifs, and every
    source ink/blank cell classification."""
    points=[(i%w,i//w) for i,b in enumerate(bits) if b]
    if not points:return []
    x0,y0=min(x for x,y in points),min(y for x,y in points)
    x1,y1=max(x for x,y in points)+1,max(y for x,y in points)+1
    box=(x0,y0,x1-x0,y1-y0);original_bounds=(x0,y0,x1,y1)
    orig_areas=[area(p) for p in original]
    def valid(ps):
        pts=[p for poly in ps for p in poly]
        if not pts:return False
        if (min(p[0] for p in pts),min(p[1] for p in pts),max(p[0] for p in pts),max(p[1] for p in pts))!=original_bounds:return False
        for poly,oa in zip(ps,orig_areas):
            a=area(poly)
            if abs(a)<max(0.25,0.50*abs(oa)) or a*oa<=0:return False
        for i,b in enumerate(bits):
            ink,distance=source_classification((i%w+0.5,i//w+0.5),ps)
            if ink!=bool(b) or distance<(ink_clear if b else blank_clear):return False
        return True
    polys=[[tuple(p) for p in poly] for poly in original]
    for pi in range(len(polys)):
        diag=_smooth_diagonal_chain(polys[pi],h)
        if diag and len(diag)==1:
            cand=polys.copy();cand[pi]=diag[0]
            if valid(cand):polys=cand
    for pi in range(len(polys)):
        changed=True
        while changed:
            changed=False;p=polys[pi];n=len(p);runs=_find_stairs(p);paired=False
            for i in range(len(runs)):
                c1,s1,_,dx1,dy1=runs[i]
                if _is_slab_serif(p,s1,c1,y0,y1,char,bold):continue
                rot=p[s1:]+p[:s1]
                for j in range(i+1,len(runs)):
                    c2,s2,_,dx2,dy2=runs[j]
                    if _is_slab_serif(p,s2,c2,y0,y1,char,bold):continue
                    if dx1*dx2>=0 or dy1*dy2>=0 or abs(dx1*dy2-dy1*dx2)>max(abs(dx1),abs(dy1)):continue
                    s2r=(s2-s1)%n
                    if s2r<c1 or s2r+c2>n:continue
                    for off in (0.35,0.42,0.28,0.48,0.20,-0.35,-0.42,-0.28):
                        def chord(st,cnt,sign_off):
                            b,e=rot[st],rot[(st+cnt)%n];dx,dy=e[0]-b[0],e[1]-b[1];L=hypot(dx,dy)
                            if L<1e-6:return None
                            nx,ny=-dy/L,dx/L
                            l1,l2=(b[0]+nx*sign_off,b[1]+ny*sign_off),(e[0]+nx*sign_off,e[1]+ny*sign_off)
                            pv,nv=rot[(st-1)%n],rot[(st+cnt+1)%n]
                            nb,ne=_line_intersect(l1,l2,pv,b),_line_intersect(l1,l2,e,nv)
                            if nb is None or ne is None or not (_on_segment(pv,b,nb,0.5) and _on_segment(e,nv,ne,0.5)):return None
                            return ((max(x0,min(x1,nb[0])),max(y0,min(y1,nb[1]))),(max(x0,min(x1,ne[0])),max(y0,min(y1,ne[1]))))
                        cp1,cp2=chord(0,c1,off),chord(s2r,c2,off)
                        if cp1 is None or cp2 is None:continue
                        mid=rot[c1+1:s2r] if s2r>c1 else []
                        tail=rot[s2r+c2+1:] if s2r+c2<n else []
                        np=_dedup_poly([cp1[0],cp1[1]]+mid+[cp2[0],cp2[1]]+tail)
                        if len(np)<3:continue
                        cand=polys.copy();cand[pi]=np
                        if valid(cand):polys=cand;changed=True;paired=True;break
                    if paired:break
                if paired:break
    for pi in range(len(polys)):
        changed=True
        while changed:
            changed=False;p=polys[pi]
            for count,start,_,_,_ in _find_stairs(p):
                if _is_slab_serif(p,start,count,y0,y1,char,bold):continue
                for off in (0.0,0.14,-0.14,0.22,-0.22,0.28,-0.28,0.34,-0.34,0.40,-0.40,0.46,-0.46):
                    np=_replace_stair(p,start,count,off)
                    if np is None or len(np)<3:continue
                    cand=polys.copy();cand[pi]=np
                    if valid(cand):polys=cand;changed=True;break
                if changed:break
    return normalize(polys,box,h)


def shape_symbol(font,code,name,source_contours):
    """Clean optical outlines for diagonal/chevron/curved symbols, preventing
    zero-area collapses and diamond distortions while preserving exact source
    extents and positive ink coverage."""
    index=code-font['first']
    if not 0<=index<len(font['glyphs']):raise ValueError('glyph code outside font range')
    char=chr(code);bits=font['glyphs'][index];w,h=font['width'],font['height']
    if not any(bits):return []
    if char in '!|[]=-_.:+#' or (char=='$' and name in ('6X6.FNT','8X6.FNT')):return source_contours
    pts=[(i%w,i//w) for i,b in enumerate(bits) if b]
    x0,y0=min(x for x,y in pts),min(y for x,y in pts)
    x1,y1=max(x for x,y in pts)+1,max(y for x,y in pts)+1
    box=(x0,y0,x1-x0,y1-y0);bold=(name=='8X8.FNT')
    wt=(1.85,1.0) if bold else (0.95,0.95)
    if char in '/\\':
        top_xs=[x for x,y in pts if y==y0];bot_xs=[x for x,y in pts if y==y1-1]
        tx=(min(top_xs)+max(top_xs)+1)/2.0;bx=(min(bot_xs)+max(bot_xs)+1)/2.0
        return normalize(stroke([(tx,y0+0.5),(bx,y1-0.5)],weight=wt,caps=(1.2,1.2)),box,h)
    if char in '<>':
        ym=(y0+y1)/2.0
        xl,xr=x0+(1.0 if bold else 0.5),x1-(1.0 if bold else 0.5)
        p=[(xr,y0+0.5),(xl,ym),(xr,y1-0.5)] if char=='<' else [(xl,y0+0.5),(xr,ym),(xl,y1-0.5)]
        return normalize(stroke(p,weight=(1.6,1.0) if bold else (0.95,0.95),caps=(1.0,1.0)),box,h)
    if char=='^':
        xm=(x0+x1)/2.0;pad=0.9 if bold else 0.5
        return normalize(stroke([(x0+pad,y1-0.5),(xm,y0+0.5),(x1-pad,y1-0.5)],
                                weight=(1.6,1.0) if bold else (0.95,0.95),caps=(1.0,1.0)),box,h)
    if char=='%':
        if name=='STENCIL.FNT':
            out=[[(0.0,0.0),(3.0,0.0),(3.0,3.0),(0.0,3.0)],[(1.0,2.0),(2.0,2.0),(2.0,1.0),(1.0,1.0)],
                 [(4.0,3.0),(7.0,3.0),(7.0,6.0),(4.0,6.0)],[(5.0,5.0),(6.0,5.0),(6.0,4.0),(5.0,4.0)]]
            out.extend(stroke([(6.5,0.5),(1.5,5.5)],weight=(0.95,0.95),caps=(1.2,1.2)))
            return normalize(out,box,h)
        out=[]
        for poly in source_contours:
            pxs=[p[0] for p in poly];pys=[p[1] for p in poly]
            pw,ph=max(pxs)-min(pxs),max(pys)-min(pys)
            if pw>=4 and ph>=4:
                inset=1.0 if bold else 0.5
                s=stroke([(max(pxs)-inset,min(pys)+0.5),(min(pxs)+inset,max(pys)-0.5)],
                         weight=(1.8,1.0) if bold else (0.95,0.95),caps=(1.2,1.2))
                out.extend(normalize(s,(min(pxs),min(pys),pw,ph),h))
            else:out.append(poly)
        return normalize(out,box,h)
    if char in '()':
        if bold:
            xl=x0+1.0;xr=x1-1.0;yt=y0+0.5;yb=y1-0.5
            p=[(xr,yt),(xl,yt+2.0),(xl,yb-2.0),(xr,yb)] if char=='(' else [(xl,yt),(xr,yt+2.0),(xr,yb-2.0),(xl,yb)]
            return normalize(stroke(p,weight=(2.0,1.0),caps=(0.8,0.8)),box,h)
        xl=x0+0.5;xr=x1-0.5;yt=y0+0.5;yb=y1-0.5
        c=min(1.0,(x1-x0)*0.45,(y1-y0)/3.2)
        if char=='(':
            p=[(x1,yt),(xl+c,yt),(xl,yt+c),(xl,yb-c),(xl+c,yb),(x1,yb)]
        else:
            p=[(x0,yt),(xr-c,yt),(xr,yt+c),(xr,yb-c),(xr-c,yb),(x0,yb)]
        return normalize(stroke(p,weight=(1.0,1.0)),box,h)
    if char in '{}' and (x1-x0)>=3:
        return smooth_source_guided(bits,w,h,source_contours,char=char,bold=(name in ('8X8.FNT','STENCIL.FNT')),ink_clear=0.22,blank_clear=0.10)
    return smooth_source_guided(bits,w,h,source_contours,char=char,bold=(name in ('8X8.FNT','STENCIL.FNT')),ink_clear=0.22,blank_clear=0.10)


def lowercase(font,code,name,original):
    """Cohesive, face-authentic vector lowercase matching each face's uppercase
    stroke weight, bevels, slab serifs, and deliberate stencil slits while
    preserving exact source bounding boxes and distinctive letter topologies.
    """
    index=code-font['first']
    if not 0<=index<len(font['glyphs']):raise ValueError('glyph code outside font range')
    bits=font['glyphs'][index];w,h=font['width'],font['height']
    ch=chr(code)
    pts=[(i%w,i//w) for i,b in enumerate(bits) if b]
    if not pts:return []
    x0=min(x for x,y in pts);y0=min(y for x,y in pts)
    x1=max(x for x,y in pts)+1;y1=max(y for x,y in pts)+1
    box=(x0,y0,x1-x0,y1-y0)

    bold=name in ('8X8.FNT','STENCIL.FNT')
    stencil=(name=='STENCIL.FNT')
    wx,wy=(2.0,1.0) if bold else (1.0,1.0)
    weight=(wx,wy)
    left=x0+wx/2.0;right=x1-wx/2.0
    top=y0+wy/2.0;bottom=y1-wy/2.0
    cx=(x0+x1)/2.0

    if name=='STENCIL.FNT':
        xtop_y=2.0;base_y=7.0
    elif name=='8X8.FNT':
        xtop_y=2.0;base_y=7.0
    elif name=='8X6.FNT':
        xtop_y=2.0;base_y=6.0
    else:
        xtop_y=1.0;base_y=5.0

    # Authentic bowl vertical limits (ensuring clear descender projection below
    # the bowl on g/p/q/y and clear ascenders above the bowl on b/d/h/k/l/t).
    btop=max(y0,xtop_y) if ch in 'bdhklt' else y0
    if ch in 'gpqy':
        if name=='STENCIL.FNT' and ch in 'gpq':
            btop=1.0;bbot=5.0
        elif name=='8X8.FNT':
            btop=2.0;bbot=6.0
        elif name=='8X6.FNT':
            btop=2.0;bbot=6.0
        elif name=='6X6.FNT':
            btop=1.0;bbot=4.0
        else:
            bbot=min(y1,base_y)
    else:
        bbot=y1

    bt=btop+wy/2.0;bb=bbot-wy/2.0
    bmid=(bt+bb)/2.0
    bevel=min(0.75,(right-left)/3.0,(bb-bt)/3.0)

    out_p=[]
    def line(p,closed=False,wt=weight,caps=(0,0)):
        out_p.extend(stroke(p,wt,closed,caps))

    def ext_line(p,wt=weight,top_t=None,bot_t=None):
        t_hi=y0 if top_t is None else top_t
        t_lo=y1 if bot_t is None else bot_t
        caps=[]
        for q,near in [(p[0],p[1]),(p[-1],p[-2])]:
            amt=0.0
            if q[1] in (y0,top,bottom,y1,bt,bb) and abs(q[1]-near[1])>1e-5:
                dx,dy=(q[0]-near[0])/wt[0],(q[1]-near[1])/wt[1]
                L=hypot(dx,dy)
                target=t_hi if q[1]<=(t_hi+t_lo)/2 else t_lo
                amt=(abs(target-q[1])/wt[1]*L+abs(dx)/2)/abs(dy)+1e-4
            caps.append(amt)
        return stroke(p,wt,False,caps)

    def add_ext(p,wt=weight,top_t=None,bot_t=None):
        polys=ext_line(p,wt,top_t,bot_t)
        if top_t is not None or bot_t is not None:
            t_hi=y0 if top_t is None else top_t
            t_lo=y1 if bot_t is None else bot_t
            polys=normalize(polys,(x0,t_hi,x1-x0,t_lo-t_hi),h)
        out_p.extend(polys)

    def bowl(l,r,t,b,c=bevel):
        c=min(c,max(0.25,(r-l)/3.0),max(0.25,(b-t)/3.0))
        return [(l+c,t),(r-c,t),(r,t+c),(r,b-c),(r-c,b),(l+c,b),(l,b-c),(l,t+c)]

    s_left=(x0+1.0+wx/2.0) if bold else left
    s_right=(x1-1.0-wx/2.0) if bold else right

    if ch=='o':
        line(bowl(left,right,top,bottom),True)
    elif ch=='c':
        c=min(bevel,(bottom-top)/3.0)
        line([(right,top+c+0.35),(right,top+c),(right-c,top),
              (left+c,top),(left,top+c),(left,bottom-c),
              (left+c,bottom),(right-c,bottom),(right,bottom-c),(right,bottom-c-0.35)])
    elif ch=='e':
        c=min(bevel,(bottom-top)/3.0)
        if name=='8X6.FNT':
            ym=y0+1.5
            line([(right,ym),(right,top+c),(right-c,top),(left+c,top),
                  (left,top+c),(left,bottom-c),(left+c,bottom),(x1,bottom)])
            line([(left,ym),(right,ym)])
        else:
            ym=(top+bottom)/2.0
            line([(right,ym),(right,top+c),(right-c,top),(left+c,top),
                  (left,top+c),(left,bottom-c),(left+c,bottom),(right-c,bottom),(right,bottom-c)])
            line([(left,ym),(right,ym)])
    elif ch=='a':
        if name=='8X8.FNT':
            c=min(0.65,(right-left)/3.5)
            ym=y0+2.5
            rs=x1-1.0-wx/2.0 if (x1-x0)>=7 else right
            line([(left+c,top),(rs-c,top),(rs,top+c),(rs,y1)])
            line([(rs,ym),(left+c,ym),(left,ym+c),(left,bottom-c),(left+c,bottom),(rs,bottom)])
            if (x1-x0)>=7:out_p.append(rect(x1-3,y1-1,3,1))
        else:
            rs=x1-1.0-wx/2.0 if (bold and (x1-x0)>=7) else right
            c=min(bevel,(bottom-top)/3.0)
            line([(rs,y0),(rs,y1)])
            line([(rs,top),(left+c,top),(left,top+c),(left,bottom-c),(left+c,bottom),(rs,bottom)])
            if bold and (x1-x0)>=7:out_p.append(rect(x1-3,y1-1,3,1))
    elif ch=='b':
        ls=s_left if (bold and (x1-x0)>=6) else left
        c=min(bevel,(bb-bt)/3.0)
        line([(ls,y0),(ls,y1)])
        line([(ls,bt),(right-c,bt),(right,bt+c),(right,bb-c),(right-c,bb),(ls,bb)])
        if bold and (x1-x0)>=6:out_p += [rect(x0,y0,3,1),rect(x0,y1-1,2.5,1)]
    elif ch=='d':
        rs=s_right if (bold and (x1-x0)>=6) else right
        c=min(bevel,(bb-bt)/3.0)
        line([(rs,y0),(rs,y1)])
        line([(rs,bt),(left+c,bt),(left,bt+c),(left,bb-c),(left+c,bb),(rs,bb)])
        if bold and (x1-x0)>=6:out_p += [rect(x1-4,y0,3,1),rect(x1-3,y1-1,3,1)]
    elif ch=='p':
        ls=s_left if (bold and (x1-x0)>=6) else left
        c=min(bevel,(bb-bt)/3.0)
        line([(ls,y0),(ls,y1)])
        line([(ls,bt),(right-c,bt),(right,bt+c),(right,bb-c),(right-c,bb),(ls,bb)])
        if bold and (x1-x0)>=6:out_p += [rect(x0,y0,2.5,1),rect(x0,y1-1,4,1)]
    elif ch=='q':
        rs=s_right if (bold and (x1-x0)>=6) else right
        c=min(bevel,(bb-bt)/3.0)
        line([(rs,y0),(rs,y1)])
        line([(rs,bt),(left+c,bt),(left,bt+c),(left,bb-c),(left+c,bb),(rs,bb)])
        if bold and (x1-x0)>=6:out_p += [rect(x1-4,y1-1,4,1)]
    elif ch=='g':
        rs=right
        c=min(bevel,(bb-bt)/3.0)
        line([(rs,bt),(left+c,bt),(left,bt+c),(left,bb-c),(left+c,bb),(rs,bb)])
        dc=min(0.75,max(0.35,(bottom-bb)/1.8))
        line([(rs,y0),(rs,bottom-dc),(rs-dc,bottom),(x0,bottom)])
    elif ch=='h':
        ls=s_left if (bold and (x1-x0)>=7) else left
        c=min(bevel,(right-ls)/2.5)
        line([(ls,y0),(ls,y1)])
        line([(ls,bt),(right-c,bt),(right,bt+c),(right,y1)])
        if bold and (x1-x0)>=7:out_p += [rect(x0,y0,3,1),rect(x0,y1-1,3,1)]
    elif ch=='n':
        c=min(bevel,(right-left)/2.5)
        line([(left,y0),(left,y1)])
        line([(left,top),(right-c,top),(right,top+c),(right,y1)])
    elif ch=='u':
        c=min(bevel,(right-left)/2.5)
        line([(left,y0),(left,bottom-c),(left+c,bottom),(right,bottom)])
        line([(right,y0),(right,y1)])
    elif ch=='r':
        ls=s_left if (bold and (x1-x0)>=6) else left
        c=min(bevel,(right-ls)/2.5)
        line([(ls,y0),(ls,y1)])
        hook_drop=1.6 if name=='8X8.FNT' else (1.2 if stencil else (0.9 if name=='6X6.FNT' else 0.0))
        if hook_drop>0:
            line([(ls,top),(right-c,top),(right,top+c),(right,top+c+hook_drop)])
        else:
            line([(ls,top),(x1,top)])
        if bold and (x1-x0)>=6:out_p += [rect(x0,y1-1,4,1)]
    elif ch=='f':
        c=min(0.75,(right-left)/2.5)
        stem_x=x0+2.0 if bold else (x0+1.5 if name=='6X6.FNT' else left)
        if name=='8X6.FNT':
            line([(left,y1),(left,top+c),(left+c,top),(x1,top)])
            line([(x0,y0+2.5),(x0+3.0,y0+2.5)])
        else:
            line([(stem_x,y1),(stem_x,top+c),(stem_x+c,top),(right-c*0.5,top),(right,top+c),(right,top+c+0.25)])
            bar_y=y0+(3.5 if bold else 2.5)
            bar_r=min(x1,stem_x+(2.5 if bold else 2.0))
            line([(x0,bar_y),(bar_r,bar_y)],wt=(1.0,1.0))
            if bold:out_p.append(rect(x0,y1-1,4,1))
    elif ch=='t':
        if name=='8X6.FNT':
            c=min(0.75,(bottom-top)/3.0)
            line([(left,y0),(left,bottom-c),(left+c,bottom),(x1,bottom)])
            line([(x0,y0+2.5),(x0+3.0,y0+2.5)])
        else:
            stem_x=x0+(2.0 if bold else 1.5)
            c=min(0.65,(x1-stem_x)/2.0)
            line([(stem_x,y0),(stem_x,bottom-c),(stem_x+c,bottom),(x1,bottom)])
            bar_y=y0+(2.5 if bold else 1.5)
            line([(x0,bar_y),(min(x1,stem_x+2.5),bar_y)],wt=(1.0,1.0))
    elif ch=='i':
        if name=='8X6.FNT':
            out_p.append(rect(x0,y0,1,1))
            c=0.65
            line([(x0+0.5,y0+2.0),(x0+0.5,bottom-c),(x0+0.5+c,bottom),(x1,bottom)])
        elif bold:
            sx=cx
            out_p.append(rect(sx-1.0,y0,2,1))
            line([(sx,y0+2.0),(sx,y1)])
            out_p += [rect(sx-2.0,y0+2.0,3,1),rect(x0,y1-1,x1-x0,1)]
        else:
            out_p.append(rect(x0,y0,1,1))
            out_p.append(rect(x0,y0+2,1,y1-y0-2))
    elif ch=='l':
        if name=='8X6.FNT':
            c=0.75
            line([(left,y0),(left,bottom-c),(left+c,bottom),(x1,bottom)])
        elif bold:
            sx=cx
            line([(sx,y0),(sx,y1)])
            out_p += [rect(sx-2.0,y0,3,1),rect(x0,y1-1,x1-x0,1)]
        else:
            out_p.append(rect(x0,y0,1,y1-y0))
    elif ch=='j':
        if bold:
            out_p.append(rect(right-1.0,y0,2,1))
            c=min(0.75,(right-left)/2.5)
            line([(right,y0+2.0),(right,bottom-c),(right-c,bottom),(left+c,bottom),(left,bottom-c),(left,bottom-c-0.25)])
        elif name=='8X6.FNT':
            out_p.append(rect(x1-1,y0,1,1))
            c=0.75
            line([(right,y0+2.0),(right,bottom-c),(right-c,bottom),(left+c,bottom),(left,bottom-c),(left,bottom-c-0.25)])
        else:
            c=0.65
            line([(right,y0),(right,bottom-c),(right-c,bottom),(left+c,bottom),(left,bottom-c),(left,bottom-c-0.25)])
    elif ch=='k':
        ls=s_left if (bold and (x1-x0)>=6) else left
        ym=(bt+bb)/2.0
        line([(ls,y0),(ls,y1)])
        arm_wt=(1.65,1.0) if bold else (1.0,1.0)
        kx=ls+(0.6 if stencil else 0.0)
        add_ext([(right,bt),(kx,ym),(right,bb)],wt=arm_wt,top_t=btop,bot_t=bbot)
        if bold and (x1-x0)>=6:out_p += [rect(x0,y0,3,1),rect(x0,y1-1,3,1)]
    elif ch=='m':
        if name=='6X6.FNT':
            add_ext([(left,y1),(left,top),(cx,bmid+0.5),(right,top),(right,y1)])
        elif bold:
            c=0.55
            line([(left,y0),(left,y1)])
            line([(right,y0),(right,y1)])
            line([(cx,top+0.5),(cx,y1-1.0)],wt=(1.0,1.0))
            line([(left,top),(cx-c,top),(cx,top+c)],wt=(1.0,1.0))
            line([(cx,top+c),(cx+c,top),(right-c,top),(right,top+c)],wt=(1.0,1.0))
        else:
            c=0.55
            line([(left,y1),(left,top),(cx-c,top),(cx,top+c),(cx,y1)])
            line([(cx,top+c),(cx+c,top),(right-c,top),(right,top+c),(right,y1)])
    elif ch=='w':
        if name=='6X6.FNT':
            add_ext([(left,y0),(left,bottom),(cx,bmid-0.5),(right,bottom),(right,y0)])
        elif name=='8X6.FNT':
            c=0.55
            line([(left,y0),(left,bottom-c),(left+c,bottom),(cx-c,bottom),(cx,bottom-c),(cx,y0)])
            line([(cx,bottom-c),(cx+c,bottom),(right-c,bottom),(right,bottom-c),(right,y0)])
        else:
            w_wt=(1.6,1.0)
            wl=x0+w_wt[0]/2.0;wr=x1-w_wt[0]/2.0
            peak_y=bmid-0.35 if name=='8X8.FNT' else bmid-0.15
            add_ext([(wl,top),(wl+0.5,bottom),(cx,peak_y),(wr-0.5,bottom),(wr,top)],wt=w_wt)
    elif ch=='v':
        v_wt=(1.7,1.0) if bold else (1.0,1.0)
        add_ext([(left,top),(cx,bottom),(right,top)],wt=v_wt)
    elif ch=='x':
        x_wt=(1.7,1.0) if bold else (1.0,1.0)
        add_ext([(left,top),(right,bottom)],wt=x_wt)
        add_ext([(right,top),(left,bottom)],wt=x_wt)
    elif ch=='y':
        if name=='STENCIL.FNT':
            y_wt=(1.55,1.0)
            add_ext([(right,top),(left+0.6,bottom)],wt=y_wt)
            add_ext([(left,top),(cx-0.1,bmid+0.5)],wt=y_wt)
        else:
            c=min(bevel,(bb-bt)/3.0)
            line([(left,y0),(left,bb-c),(left+c,bb),(right,bb)])
            dc=min(0.75,max(0.35,(bottom-bb)/1.8))
            line([(right,y0),(right,bottom-dc),(right-dc,bottom),(x0,bottom)])
    elif ch=='z':
        z_wt=(1.8,1.0) if bold else (1.0,1.0)
        line([(x0,top),(x1,top)],wt=(1.0,1.0))
        line([(x0,bottom),(x1,bottom)],wt=(1.0,1.0))
        add_ext([(right,top),(left,bottom)],wt=z_wt)
    elif ch=='s':
        c=min(bevel,(bottom-top)/4.0)
        if name=='8X6.FNT':
            line([(x1,top),(cx+0.4,top),(cx-0.4,bottom),(x0,bottom)])
        else:
            line([(x1,top),(left+c,top),(left,top+c),(left,bmid-c),
                  (left+c,bmid),(right-c,bmid),(right,bmid+c),
                  (right,bottom-c),(right-c,bottom),(x0,bottom)])

    if stencil:
        gap=0.75
        if ch=='o':
            for y in (y0,y1-1):out_p=cut(out_p,(cx-gap/2,y,gap,1.0))
        elif ch in 'bdpq':
            sx=(s_left+1.0) if ch in 'bp' else (s_right-1.0-gap)
            for y in (btop,bbot-1):out_p=cut(out_p,(sx,y,gap,1.0))
        elif ch=='a':
            rs=x1-1.0-wx/2.0 if (x1-x0)>=7 else right
            for y in (y0,y1-1):out_p=cut(out_p,(rs-1.0-gap,y,gap,1.0))
        elif ch in 'ce':
            out_p=cut(out_p,(cx-gap/2,y0,gap,1.0))
            if ch=='e':out_p=cut(out_p,(cx-gap/2,bmid-0.5,gap,1.0))
            else:out_p=cut(out_p,(cx-gap/2,y1-1,gap,1.0))
        elif ch=='g':
            out_p=cut(out_p,(right-1.0-gap,btop,gap,1.0))
            out_p=cut(out_p,(right-1.0-gap,bbot-1,gap,1.0))
        elif ch in 'hn':
            sx=(s_left+1.0) if ch=='h' else (left+1.0)
            out_p=cut(out_p,(sx,btop,gap,1.0))
        elif ch=='u':
            out_p=cut(out_p,(right-1.0-gap,y1-1,gap,1.0))
        elif ch=='k':
            out_p=cut(out_p,(s_left+1.0,y0,gap,y1-y0))
        elif ch=='s':
            for y in (y0,y1-1):out_p=cut(out_p,(cx-gap/2,y,gap,1.0))

    return normalize(out_p,box,h)


def shape(font,code,name,source_contours=None):
    index=code-font['first']
    if not 0<=index<len(font['glyphs']):raise ValueError('glyph code outside font range')
    char=chr(code);bits=font['glyphs'][index];w=font['width'];h=font['height']
    if not any(bits) or not char.isascii() or not char.isalnum():return None
    points=[(i%w,i//w) for i,b in enumerate(bits) if b]
    x0,y0=min(x for x,y in points),min(y for x,y in points)
    x1,y1=max(x for x,y in points)+1,max(y for x,y in points)+1
    if char.islower():
        if source_contours is None:raise ValueError('lowercase requires original contour topology')
        return lowercase(font,code,name,source_contours)
    bold=name in ['8X8.FNT','STENCIL.FNT'];stencil=name=='STENCIL.FNT'
    weight=(2.0,1.0) if bold else (1.0,1.0)
    wx,wy=weight;left=x0+wx/2;right=x1-wx/2;top=y0+wy/2;bottom=y1-wy/2
    # Original uppercase slab stems sit one cell in from their left cap/foot serifs.
    serif=bold and char in 'BDEFHKLPR'
    if serif:left=x0+1+wx/2
    if char in 'IEFTL':
        return None # Already rectilinear: retain distinctive source serifs.
    mid=(top+bottom)/2;cx=(left+right)/2
    bevel=min(0.75,(right-left)/3,(bottom-top)/3)
    out=[]
    def line(p,closed=False,weights=weight):
        caps=[]
        for q,near in [(p[0],p[1]),(p[-1],p[-2])]:
            amount=0
            if (char.isupper() or char.isdigit()) and q[1] in (y0,top,bottom,y1) and q[1]!=near[1]:
                dx,dy=(q[0]-near[0])/weights[0],(q[1]-near[1])/weights[1]
                length=hypot(dx,dy)
                target=y0 if q[1] in (y0,top) else y1
                # Even the inset corner of a diagonal terminal must reach the
                # cap/baseline before clipping; extending by a fixed distance
                # leaves steep diagonals with a slanted, prematurely cut foot.
                amount=(abs(target-q[1])/weights[1]*length+abs(dx)/2)/abs(dy)+1e-5
            caps.append(amount)
        out.extend(stroke(p,weights,closed,caps))
    def bowl(l,r,t,b,c=bevel):
        c=min(c,(r-l)/3,(b-t)/3)
        return [(l+c,t),(r-c,t),(r,t+c),(r,b-c),(r-c,b),(l+c,b),(l,b-c),(l,t+c)]
    def cap_curve(t,b):
        c=min(bevel,(b-t)/3)
        return [(left,t),(right-c,t),(right,t+c),(right,b-c),(right-c,b),(left,b)]
    # Uppercase designs retain the source's flat-top A, low technical M,
    # broad monospaced bowls and military slab/stencil construction.
    if char in 'O0':
        line(bowl(left,right,top,bottom),True)
        if char=='0' and name=='8X8.FNT':line([(left,bottom),(right,top)],weights=(1,1))
    elif char=='D':line(cap_curve(top,bottom),True)
    elif char=='A':
        if bold:
            line([(left,bottom),(cx,top),(right,bottom)])
            line([(left+(right-left)*0.2,mid+0.5),(right-(right-left)*0.2,mid+0.5)])
        else:
            line([(left,bottom),(left,top+bevel),(left+bevel,top),(right-bevel,top),(right,top+bevel),(right,bottom)])
            line([(left,mid),(right,mid)])
    elif char in 'CG':
        line([(right,top+bevel+0.5),(right,top+bevel),(right-bevel,top),(left+bevel,top),(left,top+bevel),(left,bottom-bevel),(left+bevel,bottom),(right-bevel,bottom),(right,bottom-bevel),(right,bottom-bevel-0.5)])
        if char=='G':line([(right,bottom-bevel),(right,mid+0.5),(cx,mid+0.5)])
    elif char in 'BPR':
        line([(left,bottom),(left,top)])
        line(cap_curve(top,mid))
        if char=='B':line(cap_curve(mid,bottom))
        # Aim R's leg at its actual baseline centre, so clipping does not shave
        # away the foot's width after extending the formerly slanted terminal.
        if char=='R':line([(cx,mid),(right,y1)])
    elif char=='H':
        line([(left,top),(left,bottom)]);line([(right,top),(right,bottom)]);line([(left,mid),(right,mid)])
    elif char=='J':line([(right,top),(right,bottom-bevel),(right-bevel,bottom),(left+bevel,bottom),(left,bottom-bevel)])
    elif char=='K':
        line([(left,top),(left,bottom)]);line([(right,top),(left,mid),(right,bottom)])
    elif char=='M':line([(left,bottom),(left,top),(cx,mid+bevel),(right,top),(right,bottom)])
    elif char=='N':line([(left,bottom),(left,top),(right,bottom),(right,top)])
    elif char=='Q':
        line(bowl(left,right,top,bottom),True);line([(cx,mid),(right,bottom)])
    elif char in 'S235689':
        # Figures and S use common square-ended, bevelled bowls, with no
        # narrow triangular notches at their spine/crossbar joins.
        c=min(bevel,(bottom-top)/4)
        if char=='S':line([(right,top),(left+c,top),(left,top+c),(left,mid-c),(left+c,mid),(right-c,mid),(right,mid+c),(right,bottom-c),(right-c,bottom),(left,bottom)])
        elif char=='2':line([(left,top),(right-c,top),(right,top+c),(right,mid-c),(right-c,mid),(left+c,mid),(left,mid+c),(left,bottom),(right,bottom)])
        elif char=='3':
            line([(left,top),(right-c,top),(right,top+c),(right,mid-c),(right-c,mid),(cx,mid)])
            line([(right-c,mid),(right,mid+c),(right,bottom-c),(right-c,bottom),(left,bottom)])
        elif char=='5':line([(right,top),(left,top),(left,mid),(right-c,mid),(right,mid+c),(right,bottom-c),(right-c,bottom),(left,bottom)])
        elif char=='6':
            line([(right,top),(left+c,top),(left,top+c),(left,bottom-c),(left+c,bottom),(right-c,bottom),(right,bottom-c),(right,mid+c),(right-c,mid),(left,mid)])
        elif char=='8':
            line(bowl(left,right,top,mid,c),True);line(bowl(left,right,mid,bottom,c),True)
        elif char=='9':
            line(bowl(left,right,top,mid,c),True);line([(right,mid),(right,bottom-c),(right-c,bottom),(left,bottom)])
    elif char=='U':line([(left,top),(left,bottom-bevel),(left+bevel,bottom),(right-bevel,bottom),(right,bottom-bevel),(right,top)])
    elif char=='V':line([(left,top),(cx,bottom),(right,top)])
    elif char=='W':line([(left,top),(left,bottom),(cx,mid+bevel),(right,bottom),(right,top)])
    elif char=='X':line([(left,top),(right,bottom)]);line([(right,top),(left,bottom)])
    elif char=='Y':
        if name=='8X6.FNT':line([(left,top),(left,mid-bevel),(left+bevel,mid),(right-bevel,mid),(right,mid-bevel),(right,top)])
        else:line([(left,top),(cx,mid),(right,top)])
        line([(cx,mid),(cx,bottom)])
    elif char=='Z':line([(left,top),(right,top),(left,bottom),(right,bottom)])
    elif char=='4':
        line([(left,top),(left,mid),(right,mid)] if name=='8X6.FNT' else [(right,top),(left,mid+bevel),(right,mid+bevel)])
        line([(right,top),(right,bottom)])
    elif char=='7':
        if name=='8X6.FNT':return None
        line([(left,top),(right,top),(cx,bottom)])
    elif char=='1':return None
    else:return None
    # Slab serifs use one shared thickness and are kept square-ended.
    if serif:
        out += [rect(x0,y0,3,1),rect(x0,y1-1,3,1)]
    if bold and char=='Y':out.append(rect(cx-1.5,y1-1,3,1))
    if stencil:
        # Deliberate regular-width stencil bridges in the original regions.
        gap=0.75
        if char=='R':
            # The original R has a continuous channel between its slab stem
            # and bowl/leg. Short cuts left a near-touching knee and stray nib.
            out=cut(out,(3.0,y0,0.875,y1-y0))
        elif char in 'BDOP0':
            for y in [y0,y1-1] if char in 'BDO0' else [y0,mid-0.5]:out=cut(out,(3.125,y,gap,1))
        elif char in 'CGS6':
            for y in [y0,y1-1]:out=cut(out,(2.125,y,gap,1))
    return normalize(out,(x0,y0,x1-x0,y1-y0),h)
