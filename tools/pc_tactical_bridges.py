"""Authored panel construction on original bridge/hangar surface coverage.

Original wirework, bridge gaps, endpoints and painter ownership remain exact.
Deck and cladding partitions occupy the incumbent triangles without extrusion.
"""
import copy,math
from tools.build_pc_modern_assets import MATERIALS,add_face,area2,bounds,validate_model,REGISTRY_FIELDS
FINISHES={
 'bridge_concrete_0':('stone_edge',(151,151,135),None),
 'bridge_concrete_1':('stone_edge',(143,146,134),None),
 'bridge_concrete_2':('stone_edge',(158,155,139),None),
 'bridge_concrete_3':('stone_edge',(147,147,132),None),
 'bridge_seal':('tyre',(69,74,70),None),
 'bridge_edge':('stone_edge',(176,172,151),None),
 'bridge_hangar_sheet':('equipment',(124,139,132),None),
 'bridge_hangar_seam':('equipment_edge',(77,91,86),None),
 'bridge_hangar_door':('door',(72,91,84),None),
 'bridge_roof_sheet':('equipment',(92,109,118),None),
 'bridge_flag_cloth':('cloth_light',(246,245,237),('fabric',.90,0.,.00018)),
 'bridge_flag_hem':('cloth_light',(236,236,227),('fabric',.93,0.,.00012)),
 'bridge_steel':('steel',(84,92,90),None),
 'bridge_steel_dark':('steel',(56,62,61),None),
 'bridge_lamp_lens':('lamp',(232,218,176),None),
 'bridge_scupper_void':('vent',(34,38,36),None),
 'bridge_lane_mark':('plaster',(188,182,158),('stone',.91,0.,.00025)),
 'bridge_wheel_track':('stone_edge',(118,117,106),('stone',.93,0.,.00045)),
 'bridge_blast_char':('scorch',(46,44,39),('burnt',.92,.05,.0009)),
 'bridge_skylight_glass':('glass',(54,72,78),('optic',.24,0.,0.)),
}
MATERIALS.update({k:list(v[1]) for k,v in FINISHES.items()})
SHAPES=(0,1,45,46,47,108,114)
# Original prefix-normal directions, independently verified against SHAPE.TBL.
# Coincident upper/underside owners are selected separately by the original.
DECK_NORMAL_Z={432:1,651:1,4419:1,4639:1,11023:1,11187:-1,
               12947:1,12957:1,13065:-1,13075:-1}
HANGAR_NORMAL={4843:(-1,0,0),4851:(1,0,0),4859:(-1,0,1),4867:(1,0,1),
               4875:(0,1,0),4884:(0,-1,0),4893:(0,-1,0),4915:(0,1,0)}

def _point_in_poly_xy(px,py,poly):
 inside=False;n=len(poly)
 for i in range(n):
  ax,ay=poly[i][0],poly[i][1];bx,by=poly[(i+1)%n][0],poly[(i+1)%n][1]
  if (ay>py)!=(by>py) and px<(bx-ax)*(py-ay)/(by-ay)+ax:inside=not inside
 return inside

def _rect_in_poly_xy(x0,y0,x1,y1,poly,margin=2.0):
 return all(_point_in_poly_xy(px,py,poly) for px in (x0-margin,x1+margin,(x0+x1)*.5) for py in (y0-margin,y1+margin,(y0+y1)*.5))

def _add_chamfer_pad(out,x0,y0,x1,y1,z0,z1,bx,by,mat_top,mat_side,pid,groups,part):
 ix0,ix1,iy0,iy1=x0+bx,x1-bx,y0+by,y1-by
 if ix1-ix0<1e-4 or iy1-iy0<1e-4:return
 add_face(out,[[ix0,iy0,z1],[ix1,iy0,z1],[ix1,iy1,z1],[ix0,iy1,z1]],mat_top,pid,groups,part)
 for quad in (
  [[x0,y0,z0],[x1,y0,z0],[ix1,iy0,z1],[ix0,iy0,z1]],
  [[x1,y0,z0],[x1,y1,z0],[ix1,iy1,z1],[ix1,iy0,z1]],
  [[x1,y1,z0],[x0,y1,z0],[ix0,iy1,z1],[ix1,iy1,z1]],
  [[x0,y1,z0],[x0,y0,z0],[ix0,iy0,z1],[ix0,iy1,z1]],
 ):
  add_face(out,quad,mat_side,pid,groups,part)

def _add_angled_chamfer_pad(out,cx,cy,tx,ty,hl,hw,z0,z1,bl,bw,mat_top,mat_side,pid,groups,part,poly,margin=2.0):
 ihl,ihw=hl-bl,hw-bw
 if ihl<1e-3 or ihw<1e-3:return
 nx,ny=-ty,tx
 for su in (-1.0,0.0,1.0):
  for sv in (-1.0,0.0,1.0):
   px=cx+su*(hl+margin)*tx+sv*(hw+margin)*nx
   py=cy+su*(hl+margin)*ty+sv*(hw+margin)*ny
   if not _point_in_poly_xy(px,py,poly):return
 q=[
  [cx-hl*tx-hw*nx,cy-hl*ty-hw*ny,z0],
  [cx+hl*tx-hw*nx,cy+hl*ty-hw*ny,z0],
  [cx+hl*tx+hw*nx,cy+hl*ty+hw*ny,z0],
  [cx-hl*tx+hw*nx,cy-hl*ty+hw*ny,z0],
 ]
 r=[
  [cx-ihl*tx-ihw*nx,cy-ihl*ty-ihw*ny,z1],
  [cx+ihl*tx-ihw*nx,cy+ihl*ty-ihw*ny,z1],
  [cx+ihl*tx+ihw*nx,cy+ihl*ty+ihw*ny,z1],
  [cx-ihl*tx+ihw*nx,cy-ihl*ty+ihw*ny,z1],
 ]
 add_face(out,r,mat_top,pid,groups,part)
 for i in range(4):
  j=(i+1)%4
  add_face(out,[q[i],q[j],r[j],r[i]],mat_side,pid,groups,part)

def _add_scupper(out,x0,y0,x1,y1,z_deck,pid,groups,along_x):
 bx,by=min(1.8,(x1-x0)*.14),min(1.8,(y1-y0)*.14)
 rx0,rx1,ry0,ry1=x0+bx,x1-bx,y0+by,y1-by
 gx0,gx1,gy0,gy1=rx0+bx*.9,rx1-bx*.9,ry0+by*.9,ry1-by*.9
 z_rim,z_pan=z_deck+.24,z_deck+.04
 # Outer upward-sloped curb frame rim (every face has n.z > 0).
 for quad in (
  [[x0,y0,z_deck],[x1,y0,z_deck],[rx1,ry0,z_rim],[rx0,ry0,z_rim]],
  [[x1,y0,z_deck],[x1,y1,z_deck],[rx1,ry1,z_rim],[rx1,ry0,z_rim]],
  [[x1,y1,z_deck],[x0,y1,z_deck],[rx0,ry1,z_rim],[rx1,ry1,z_rim]],
  [[x0,y1,z_deck],[x0,y0,z_deck],[rx0,ry0,z_rim],[rx0,ry1,z_rim]],
 ):
  add_face(out,quad,'bridge_edge',pid,groups,'bridge_curb_scupper_frame')
 # Inner sloped throat into dark drain pan (inward & upward normal, n.z > 0).
 for quad in (
  [[rx0,ry0,z_rim],[rx1,ry0,z_rim],[gx1,gy0,z_pan],[gx0,gy0,z_pan]],
  [[rx1,ry0,z_rim],[rx1,ry1,z_rim],[gx1,gy1,z_pan],[gx1,gy0,z_pan]],
  [[rx1,ry1,z_rim],[rx0,ry1,z_rim],[gx0,gy1,z_pan],[gx1,gy1,z_pan]],
  [[rx0,ry1,z_rim],[rx0,ry0,z_rim],[gx0,gy0,z_pan],[gx0,gy1,z_pan]],
 ):
  add_face(out,quad,'bridge_steel_dark',pid,groups,'bridge_curb_scupper_frame')
 add_face(out,[[gx0,gy0,z_pan],[gx1,gy0,z_pan],[gx1,gy1,z_pan],[gx0,gy1,z_pan]],'bridge_scupper_void',pid,groups,'bridge_curb_scupper_void')
 # Three chamfered cast-iron grate bars spanning the drain pan.
 for k in range(3):
  f=(k+1)/4.0
  if along_x:
   cx=gx0+(gx1-gx0)*f;hw=(gx1-gx0)*.07
   _add_chamfer_pad(out,cx-hw,gy0+.3,cx+hw,gy1-.3,z_pan+.02,z_deck+.18,hw*.3,.35,'bridge_steel_dark','bridge_steel',pid,groups,'bridge_curb_scupper_grate')
  else:
   cy=gy0+(gy1-gy0)*f;hw=(gy1-gy0)*.07
   _add_chamfer_pad(out,gx0+.3,cy-hw,gx1-.3,cy+hw,z_pan+.02,z_deck+.18,.35,hw*.3,'bridge_steel_dark','bridge_steel',pid,groups,'bridge_curb_scupper_grate')

def _add_hangar_master_details(out,base):
 from tools.build_pc_tactical_vehicles import box,solid,tube
 sources={p['id']:dict(p,groups=[g['offset'] for g in base['groups'] if p['id'] in g['primitive_pointers']]) for p in base['source_primitives']}
 door=[sources[4893]];front=[sources[4884]];roof_l=[sources[4859]];roof_r=[sources[4867]]
 # 1. Sliding-door overhead steel track beam, end stops, wall brackets & roller hangers.
 box(out,door,[-540.0,-1275.5,259.5],[540.0,-1253.0,261.5],'bridge_steel','hangar_door_track_beam')
 box(out,door,[-540.0,-1273.0,252.5],[540.0,-1253.0,259.5],'bridge_steel_dark','hangar_door_track_beam')
 box(out,door,[-540.0,-1276.0,250.5],[540.0,-1266.0,252.5],'bridge_steel','hangar_door_track_beam')
 for side in (-1,1):
  xa,xb=(-544.0,-540.0) if side<0 else (540.0,544.0)
  box(out,door,[xa,-1276.5,250.0],[xb,-1253.0,262.0],'bridge_steel_dark','hangar_door_track_stop')
 for x in (-520.0,-390.0,-260.0,-130.0,0.0,130.0,260.0,390.0,520.0):
  box(out,door,[x-4.5,-1266.0,251.0],[x+4.5,-1252.2,264.5],'bridge_steel','hangar_door_track_bracket')
 for x in (-370.0,-245.0,-120.0,-22.0,22.0,120.0,245.0,370.0):
  box(out,door,[x-4.0,-1272.2,232.0],[x+4.0,-1267.0,254.0],'bridge_steel','hangar_door_roller_hanger')
  tube(out,door,[x,-1275.0,255.2],[x,-1270.0,255.2],3.8,'bridge_steel_dark','hangar_door_roller_wheel',10)
  tube(out,door,[x,-1276.2,255.2],[x,-1269.2,255.2],1.5,'bridge_steel','hangar_door_roller_axle',8)
 box(out,door,[-2.2,-1272.2,2.0],[2.2,-1267.0,248.0],'bridge_steel_dark','hangar_door_center_seam')
 for x in (-14.0,14.0):
  tube(out,door,[x,-1273.5,88.0],[x,-1273.5,126.0],1.3,'bridge_steel','hangar_door_pull_handle',8)
  for z in (88.0,126.0):
   box(out,door,[x-1.6,-1273.5,z-1.6],[x+1.6,-1267.0,z+1.6],'bridge_steel_dark','hangar_door_pull_handle')
 # 2. Vertical door-leaf stiffener ribs & horizontal bracing rails.
 for x in (-388.0,-310.0,-232.0,-155.0,-78.0,-8.0,8.0,78.0,155.0,232.0,310.0,388.0):
  box(out,door,[x-2.2,-1271.2,4.0],[x+2.2,-1267.0,246.0],'bridge_hangar_seam','hangar_door_stiffener_rib')
 for xa,xb in ((-394.0,-4.0),(4.0,394.0)):
  for za,zb in ((4.0,11.0),(122.0,128.0),(239.0,246.0)):
   box(out,door,[xa,-1270.2,za],[xb,-1267.0,zb],'bridge_hangar_seam','hangar_door_brace_rail')
 # 2b. Round 32: Flush cage-capturable (<=0.34u proud) sliding-door overhead track rail,
 #     roller carriage strap brackets, leaf seams & pull-handle plates on front (y=-1252.27) & door (y=-1267.2).
 box(out,front,[-540.0,-1252.58,250.5],[540.0,-1252.22,260.5],'bridge_steel_dark','hangar_door_flush_track')
 for za,zb in ((258.5,260.8),(249.8,252.0)):
  box(out,front,[-540.0,-1252.60,za],[540.0,-1252.22,zb],'bridge_steel','hangar_door_flush_track_lip')
 for side in (-1,1):
  xa,xb=(-544.0,-536.0) if side<0 else (536.0,544.0)
  box(out,front,[xa,-1252.60,248.5],[xb,-1252.22,260.0],'bridge_steel_dark','hangar_door_flush_stop')
 for x in (-520.0,-390.0,-260.0,-130.0,0.0,130.0,260.0,390.0,520.0):
  box(out,front,[x-6.5,-1252.59,247.0],[x+6.5,-1252.22,262.0],'bridge_steel','hangar_door_flush_bracket')
 box(out,door,[-388.0,-1267.52,236.0],[388.0,-1267.16,243.5],'bridge_steel_dark','hangar_door_track_header')
 for x in (-370.0,-245.0,-120.0,-22.0,22.0,120.0,245.0,370.0):
  box(out,door,[x-6.5,-1267.54,214.0],[x+6.5,-1267.16,243.5],'bridge_steel','hangar_door_carriage_plate')
  for zb in (220.0,231.0):
   box(out,door,[x-2.4,-1267.55,zb-2.2],[x+2.4,-1267.16,zb+2.2],'bridge_steel_dark','hangar_door_carriage_bolt')
 box(out,door,[-3.2,-1267.52,8.5],[3.2,-1267.16,243.5],'bridge_steel_dark','hangar_door_flush_seam')
 for x in (-350.0,-280.0,-210.0,-140.0,-70.0,70.0,140.0,210.0,280.0,350.0):
  box(out,door,[x-1.8,-1267.48,12.0],[x+1.8,-1267.16,236.0],'bridge_hangar_seam','hangar_door_panel_seam')
 for xa,xb in ((-388.0,-4.0),(4.0,388.0)):
  box(out,door,[xa,-1267.50,122.0],[xb,-1267.16,129.0],'bridge_steel_dark','hangar_door_flush_midrail')
 for x in (-16.0,16.0):
  box(out,door,[x-4.2,-1267.54,86.0],[x+4.2,-1267.16,128.0],'bridge_steel','hangar_door_handle_plate')
  box(out,door,[x-1.8,-1267.55,92.0],[x+1.8,-1267.16,122.0],'bridge_steel_dark','hangar_door_handle_recess')
 # 3. Gable ridge vent cowl seated cleanly along the roof peak (z=400..432.5).
 box(out,roof_l,[-26.0,-1160.0,391.0],[0.0,1160.0,411.0],'bridge_hangar_seam','hangar_ridge_vent_curb')
 box(out,roof_r,[0.0,-1160.0,391.0],[26.0,1160.0,411.0],'bridge_hangar_seam','hangar_ridge_vent_curb')
 box(out,roof_l,[-18.0,-1152.0,411.0],[0.0,1152.0,421.0],'bridge_scupper_void','hangar_ridge_vent_throat')
 box(out,roof_r,[0.0,-1152.0,411.0],[18.0,1152.0,421.0],'bridge_scupper_void','hangar_ridge_vent_throat')
 for z in (413.0,417.0):
  box(out,roof_l,[-25.5,-1150.0,z],[-18.5,1150.0,z+1.8],'bridge_steel_dark','hangar_ridge_vent_louvre')
  box(out,roof_r,[18.5,-1150.0,z],[25.5,1150.0,z+1.8],'bridge_steel_dark','hangar_ridge_vent_louvre')
 for i in range(9):
  y=-1150.0+i*287.5
  box(out,roof_l,[-28.5,y-3.5,398.0],[-24.0,y+3.5,422.5],'bridge_steel','hangar_ridge_vent_stanchion')
  box(out,roof_r,[24.0,y-3.5,398.0],[28.5,y+3.5,422.5],'bridge_steel','hangar_ridge_vent_stanchion')
 solid(out,roof_l,[[[-34.0,y,418.0],[0.0,y,430.0],[0.0,y,426.5],[-34.0,y,414.5]] for y in (-1168.0,1168.0)],'bridge_roof_sheet','hangar_ridge_vent_cowl')
 solid(out,roof_r,[[[0.0,y,430.0],[34.0,y,418.0],[34.0,y,414.5],[0.0,y,426.5]] for y in (-1168.0,1168.0)],'bridge_roof_sheet','hangar_ridge_vent_cowl')
 box(out,roof_l,[-3.0,-1168.0,429.5],[0.0,1168.0,432.5],'bridge_steel','hangar_ridge_vent_cap')
 box(out,roof_r,[0.0,-1168.0,429.5],[3.0,1168.0,432.5],'bridge_steel','hangar_ridge_vent_cap')
 # 4. Exterior doorway gooseneck lamp hoods strictly inside source_bounds (y >= -1280).
 for x in (-340.0,0.0,340.0):
  box(out,front,[x-6.5,-1256.0,272.0],[x+6.5,-1252.0,284.0],'bridge_steel','hangar_lamp_mount')
  arm=((x,-1253.5,278.0),(x,-1261.0,286.0),(x,-1267.5,286.0),(x,-1269.0,280.0))
  for a,b in zip(arm,arm[1:]):
   tube(out,front,list(a),list(b),1.6,'bridge_steel_dark','hangar_lamp_gooseneck',8)
  tube(out,front,[x,-1269.0,280.2],[x,-1269.0,273.0],3.2,'bridge_steel','hangar_lamp_hood',12,tip=9.5)
  tube(out,front,[x,-1269.0,276.2],[x,-1269.0,273.5],4.0,'bridge_lamp_lens','hangar_lamp_lens',10,tip=3.2)
 # 5. West (4843) & East (4851) corrugated steel side-wall pilasters, plinths, ventilation grilles & side doors.
 #    Seated within 0.28 raw units of the x=±596.7 cladding planes so Blender's 0.384u bake cage captures 100% cleanly.
 west=[sources[4843]];east=[sources[4851]];rear=[sources[4875]]
 for wall_src,sign in ((west,-1),(east,1)):
  x_in,x_out=sorted((sign*596.62,sign*596.96))
  box(out,wall_src,[x_in,-1242.0,11.0],[x_out,1234.0,28.0],'bridge_concrete_2','hangar_side_plinth')
  box(out,wall_src,[x_in,-1242.0,231.0],[x_out,1234.0,242.0],'bridge_steel_dark','hangar_side_eave_trim')
  for i in range(9):
   yp=-1120.0+i*280.0
   box(out,wall_src,[x_in,yp-7.5,28.0],[x_out,yp+7.5,231.0],'bridge_steel','hangar_side_pilaster')
  # Round 32: Corrugated wall-cladding seam ribs & horizontal sheet-lap girt between pilasters.
  x_r0,x_r1=sorted((sign*596.65,sign*596.88))
  for i in range(8):
   yb0=-1120.0+i*280.0
   for k in range(5):
    yr=yb0+(k+1)*(280.0/6.0)
    if -176.0<yr<-104.0:
     box(out,wall_src,[x_r0,yr-1.6,134.0],[x_r1,yr+1.6,231.0],'bridge_hangar_seam','hangar_cladding_rib')
    elif (-740.0<yr<-660.0) or (380.0<yr<460.0):
     box(out,wall_src,[x_r0,yr-1.6,28.0],[x_r1,yr+1.6,169.0],'bridge_hangar_seam','hangar_cladding_rib')
    else:
     box(out,wall_src,[x_r0,yr-1.6,28.0],[x_r1,yr+1.6,231.0],'bridge_hangar_seam','hangar_cladding_rib')
   if yb0+7.5<-178.0 or yb0+272.5>-102.0:
    if yb0<-178.0<yb0+280.0:
     box(out,wall_src,[x_r0,yb0+7.5,128.0],[x_r1,-178.0,132.0],'bridge_hangar_seam','hangar_cladding_girt')
     box(out,wall_src,[x_r0,-102.0,128.0],[x_r1,yb0+272.5,132.0],'bridge_hangar_seam','hangar_cladding_girt')
    else:
     box(out,wall_src,[x_r0,yb0+7.5,128.0],[x_r1,yb0+272.5,132.0],'bridge_hangar_seam','hangar_cladding_girt')
  for yv in (-700.0,420.0):
   box(out,wall_src,[x_in,yv-38.0,170.0],[x_out,yv+38.0,214.0],'bridge_steel_dark','hangar_side_vent_frame')
   for zl in (176.0,185.0,194.0,203.0):
    box(out,wall_src,[x_in,yv-32.0,zl],[x_out,yv+32.0,zl+4.5],'bridge_scupper_void','hangar_side_vent_slat')
  x_d0,x_d1=sorted((sign*596.64,sign*596.92))
  x_h0,x_h1=sorted((sign*596.66,sign*597.02))
  x_k0,x_k1=sorted((sign*596.65,sign*596.98))
  box(out,wall_src,[x_in,-175.0,28.0],[x_out,-105.0,128.0],'bridge_steel_dark','hangar_side_door_frame')
  box(out,wall_src,[x_d0,-168.0,30.0],[x_d1,-112.0,122.0],'bridge_hangar_door','hangar_side_door_leaf')
  # Round 32: Fire-exit door drip brow, barrel hinges, panic push-bar, kickplate & vision slot.
  box(out,wall_src,[x_h0,-178.0,128.0],[x_h1,-102.0,133.5],'bridge_steel_dark','hangar_side_door_drip_brow')
  for zh in (42.0,74.0,106.0):
   box(out,wall_src,[x_h0,-169.0,zh],[x_h1,-165.0,zh+6.5],'bridge_steel','hangar_side_door_hinge')
  box(out,wall_src,[x_k0,-166.0,30.5],[x_k1,-114.0,43.0],'bridge_steel_dark','hangar_side_door_kickplate')
  for ye0,ye1 in ((-161.0,-155.0),(-125.0,-119.0)):
   box(out,wall_src,[x_h0,ye0,71.0],[x_h1,ye1,79.0],'bridge_steel_dark','hangar_side_door_pushbar_mount')
  box(out,wall_src,[x_h0,-157.0,73.0],[x_h1,-123.0,77.0],'bridge_steel','hangar_side_door_pushbar')
  box(out,wall_src,[x_k0,-150.0,96.0],[x_k1,-130.0,112.0],'bridge_steel_dark','hangar_side_door_vision_frame')
  box(out,wall_src,[x_h0,-147.0,99.0],[x_h1,-133.0,109.0],'bridge_skylight_glass','hangar_side_door_vision')
 # 6. Rear gable (4875, y=1243.73) structural pilasters, plinth, cladding seam ribs, attic vent & flagpole collars.
 box(out,rear,[-580.0,1243.65,13.0],[580.0,1244.01,30.0],'bridge_concrete_2','hangar_rear_plinth')
 box(out,rear,[-576.0,1243.66,238.0],[576.0,1243.96,244.0],'bridge_steel_dark','hangar_rear_eave_trim')
 for xr in (-380.0,-190.0,190.0,380.0):
  box(out,rear,[xr-7.0,1243.65,30.0],[xr+7.0,1244.01,240.0],'bridge_steel','hangar_rear_pilaster')
 for xr in (-540.0,-490.0,-440.0,-330.0,-280.0,-235.0,-140.0,-95.0,-48.0,0.0,48.0,95.0,140.0,235.0,280.0,330.0,440.0,490.0,540.0):
  box(out,rear,[xr-1.6,1243.66,30.0],[xr+1.6,1243.92,238.0],'bridge_hangar_seam','hangar_rear_cladding_rib')
 box(out,rear,[-64.0,1243.65,280.0],[64.0,1244.01,324.0],'bridge_steel_dark','hangar_rear_vent_frame')
 for zl in (286.0,295.0,304.0,313.0):
  box(out,rear,[-56.0,1243.65,zl],[56.0,1244.01,zl+4.5],'bridge_scupper_void','hangar_rear_vent_slat')
 # Round 32: Flagpole mast guy-wire collar rings & base plinth anchor bolts (strictly within 0.32u cage & y <= 1280).
 tube(out,rear,[0.0,1275.2,412.0],[0.0,1275.2,417.0],4.52,'bridge_steel_dark','hangar_flagpole_base_collar',12)
 for zc in (455.0,520.0,585.0):
  tube(out,rear,[0.0,1275.2,zc],[0.0,1275.2,zc+4.5],4.50,'bridge_steel_dark','hangar_flagpole_collar',12)
 for bx in (-7.2,7.2):
  for by in (1268.2,1277.4):
   box(out,rear,[bx-1.4,by-1.4,411.9],[bx+1.4,by+1.4,412.30],'bridge_steel','hangar_flagpole_plinth_bolt')
 # 7. Roof pitches (4859, 4867): standing-seam metal ribs & industrial clerestory skylight bays with muntin crossbars.
 def roof_z(ax):return 391.63+(ax-13.43)*(251.96-391.63)/(583.27-13.43)
 for roof_src,sign in ((roof_l,-1),(roof_r,1)):
  for i in range(9):
   ys=-1120.0+i*280.0
   x0,x1=sorted((sign*560.0,sign*32.0))
   z0,z1=roof_z(abs(x0)),roof_z(abs(x1))
   add_face(out,[[x0,ys-3.5,z0+.22],[x1,ys-3.5,z1+.22],[x1,ys+3.5,z1+.22],[x0,ys+3.5,z0+.22]],
            'bridge_steel_dark',roof_src[0]['id'],roof_src[0]['groups'],'hangar_roof_batten')
  for ys in (-840.0,-280.0,280.0,840.0):
   xa,xb=sorted((sign*220.0,sign*390.0))
   za,zb=roof_z(abs(xa)),roof_z(abs(xb))
   add_face(out,[[xa,ys-88.0,za+.16],[xb,ys-88.0,zb+.16],[xb,ys+88.0,zb+.16],[xa,ys+88.0,za+.16]],
            'bridge_steel_dark',roof_src[0]['id'],roof_src[0]['groups'],'hangar_skylight_frame')
   xa2,xb2=sorted((sign*232.0,sign*378.0))
   za2,zb2=roof_z(abs(xa2)),roof_z(abs(xb2))
   add_face(out,[[xa2,ys-76.0,za2+.24],[xb2,ys-76.0,zb2+.24],[xb2,ys+76.0,zb2+.24],[xa2,ys+76.0,za2+.24]],
            'bridge_skylight_glass',roof_src[0]['id'],roof_src[0]['groups'],'hangar_skylight_glass')
   # Round 32: Clerestory skylight longitudinal & transverse steel muntin frame crossbars (2x3 industrial panes).
   xm0,xm1=sorted((sign*302.0,sign*308.0))
   zm0,zm1=roof_z(abs(xm0)),roof_z(abs(xm1))
   add_face(out,[[xm0,ys-76.0,zm0+.30],[xm1,ys-76.0,zm1+.30],[xm1,ys+76.0,zm1+.30],[xm0,ys+76.0,zm0+.30]],
            'bridge_steel_dark',roof_src[0]['id'],roof_src[0]['groups'],'hangar_skylight_muntin')
   for ym in (ys-25.5,ys+25.5):
    add_face(out,[[xa2,ym-2.8,za2+.30],[xb2,ym-2.8,zb2+.30],[xb2,ym+2.8,zb2+.30],[xa2,ym+2.8,za2+.30]],
             'bridge_steel_dark',roof_src[0]['id'],roof_src[0]['groups'],'hangar_skylight_muntin')

def _add_deck_master_details(out,base):
 seen=set()
 for t in base['triangles']:
  pid=t['source_primitive']
  if pid in seen or DECK_NORMAL_Z.get(pid)!=1:continue
  seen.add(pid)
  source=next(p for p in base['source_primitives'] if p['id']==pid)
  poly=source['vertices'];groups=t['source_groups'];z_deck=poly[0][2]
  xs=[p[0] for p in poly];ys=[p[1] for p in poly]
  lo={0:min(xs),1:min(ys)};hi={0:max(xs),1:max(ys)}
  spans={0:hi[0]-lo[0],1:hi[1]-lo[1]}
  if min(spans.values())<60.0:continue
  u,v=(0,1) if spans[0]>=spans[1] else (1,0)
  along_x=(u==0)
  def rect_uv(u0,u1,v0,v1):
   return (u0,v0,u1,v1) if along_x else (v0,u0,v1,u1)
  def flat_patch(u0,u1,v0,v1,dz,mat,part):
   x0,y0,x1,y1=rect_uv(u0,u1,v0,v1)
   if _rect_in_poly_xy(x0,y0,x1,y1,poly,margin=2.0):
    add_face(out,[[x0,y0,z_deck+dz],[x1,y0,z_deck+dz],[x1,y1,z_deck+dz],[x0,y1,z_deck+dz]],mat,pid,groups,part)
  # 0. Raised precast concrete curbstone shoulders (notched cleanly at scupper stations),
  #    subtle tank/wheel wear tracks, and weathered Cold War European highway lane markings.
  v_mid=(lo[v]+hi[v])*.5
  curb_w=min(22.0,spans[v]*.075)
  n_scup=min(8,max(2,int(spans[u]/360.0)))
  scup_u=min(28.0,spans[u]*.06);scup_v=min(20.0,spans[v]*.08)
  scup_centers=[lo[u]+spans[u]*(i+.5)/n_scup for i in range(n_scup)]
  notch_hw=scup_u*.42
  n_curb=min(24,max(4,int(spans[u]/160.0)))
  for i in range(n_curb):
   cu0=lo[u]+spans[u]*i/n_curb+2.0;cu1=lo[u]+spans[u]*(i+1)/n_curb-2.0
   segs=[(cu0,cu1)]
   for uc in scup_centers:
    na,nb=uc-notch_hw-2.5,uc+notch_hw+2.5
    nxt=[]
    for sa,sb in segs:
     if nb<=sa or na>=sb:nxt.append((sa,sb))
     else:
      if na-sa>=9.0:nxt.append((sa,na))
      if sb-nb>=9.0:nxt.append((nb,sb))
    segs=nxt
   for cv0,cv1 in ((lo[v]+1.5,lo[v]+curb_w),(hi[v]-curb_w,hi[v]-1.5)):
    for sa,sb in segs:
     x0,y0,x1,y1=rect_uv(sa,sb,cv0,cv1)
     if _rect_in_poly_xy(x0,y0,x1,y1,poly,margin=1.5):
      bx,by=(2.5,3.2) if along_x else (3.2,2.5)
      _add_chamfer_pad(out,x0,y0,x1,y1,z_deck,z_deck+.30,bx,by,'bridge_edge','bridge_concrete_2',pid,groups,'bridge_curb_shoulder')
   for sv0,sv1 in ((lo[v]+curb_w+4.0,lo[v]+curb_w+9.5),(hi[v]-curb_w-9.5,hi[v]-curb_w-4.0)):
    flat_patch(cu0,cu1,sv0,sv1,.06,'bridge_lane_mark','bridge_edge_line')
   if spans[v]>=260.0:
    for dv in (-spans[v]*.27,-spans[v]*.13,spans[v]*.13,spans[v]*.27):
     flat_patch(cu0,cu1,v_mid+dv-11.0,v_mid+dv+11.0,.03,'bridge_wheel_track','bridge_wheel_track')
  dash_step=160.0;dash_len=82.0
  n_dash=max(2,int(spans[u]/dash_step))
  for i in range(n_dash):
   du0=lo[u]+(i+.22)*spans[u]/n_dash
   du1=min(hi[u]-14.0,du0+min(dash_len,spans[u]/n_dash*.54))
   if du1-du0>12.0:
    flat_patch(du0,du1,v_mid-4.2,v_mid+4.2,.07,'bridge_lane_mark','bridge_center_dash')
  # 1. Curb drainage scuppers & Round 32 recessed concrete curbstone scupper notches along both curb sides.
  for uc in scup_centers:
   for is_lo,v_edge in ((True,lo[v]+curb_w+10.0),(False,hi[v]-curb_w-10.0-scup_v)):
    x0,y0,x1,y1=rect_uv(uc-scup_u*.5,uc+scup_u*.5,v_edge,v_edge+scup_v)
    if _rect_in_poly_xy(x0,y0,x1,y1,poly,margin=2.5):
     _add_scupper(out,x0,y0,x1,y1,z_deck,pid,groups,along_x)
     vn0,vn1=(lo[v]+curb_w*.34,lo[v]+curb_w+9.5) if is_lo else (hi[v]-curb_w-9.5,hi[v]-curb_w*.34)
     flat_patch(uc-notch_hw,uc+notch_hw,vn0,vn1,.05,'bridge_scupper_void','bridge_curb_scupper_notch')
     lint_w=max(3.6,curb_w*.26)
     vl0,vl1=(lo[v]+2.0,lo[v]+2.0+lint_w) if is_lo else (hi[v]-2.0-lint_w,hi[v]-2.0)
     lx0,ly0,lx1,ly1=rect_uv(uc-notch_hw-2.5,uc+notch_hw+2.5,vl0,vl1)
     if _rect_in_poly_xy(lx0,ly0,lx1,ly1,poly,margin=1.2):
      bl=min(.9,lint_w*.25)
      bx,by=(1.2,bl) if along_x else (bl,1.2)
      _add_chamfer_pad(out,lx0,ly0,lx1,ly1,z_deck+.05,z_deck+.33,bx,by,'bridge_steel_dark','bridge_edge',pid,groups,'bridge_curb_scupper_lintel')
     for cu_a,cu_b in ((uc-notch_hw-2.5,uc-notch_hw),(uc+notch_hw,uc+notch_hw+2.5)):
      cx0,cy0,cx1,cy1=rect_uv(cu_a,cu_b,vn0,vn1)
      if _rect_in_poly_xy(cx0,cy0,cx1,cy1,poly,margin=1.2):
       bx,by=(.6,1.6) if along_x else (1.6,.6)
       _add_chamfer_pad(out,cx0,cy0,cx1,cy1,z_deck+.05,z_deck+.32,bx,by,'bridge_steel_dark','bridge_edge',pid,groups,'bridge_curb_scupper_cheek')
  # 2. Expansion-joint steel finger plates & Round 32 bolt rows flanking interior transverse deck joints.
  nu=min(24,max(4,int(spans[u]/150)))
  step=max(1,nu//4)
  for j in range(step,nu,step):
   uj=lo[u]+spans[u]*j/nu
   v0,v1=lo[v]+curb_w+4.0,hi[v]-curb_w-4.0
   for du0,du1 in ((-8.5,-1.6),(1.6,8.5)):
    x0,y0,x1,y1=rect_uv(uj+du0,uj+du1,v0,v1)
    if _rect_in_poly_xy(x0,y0,x1,y1,poly,margin=2.0):
     bx,by=(1.2,2.4) if along_x else (2.4,1.2)
     _add_chamfer_pad(out,x0,y0,x1,y1,z_deck,z_deck+.28,bx,by,'bridge_steel','bridge_steel_dark',pid,groups,'bridge_expansion_plate')
     n_eb=min(12,max(4,int((v1-v0)/48.0)))
     uc_p=uj+(du0+du1)*.5
     for b in range(n_eb):
      vc=v0+(v1-v0)*(b+.5)/n_eb
      bx0,by0,bx1,by1=rect_uv(uc_p-1.6,uc_p+1.6,vc-1.8,vc+1.8)
      _add_chamfer_pad(out,bx0,by0,bx1,by1,z_deck+.28,z_deck+.34,.45,.45,'bridge_steel_dark','bridge_steel',pid,groups,'bridge_expansion_bolt')
  # 3. Approach apron anchor bolt strips along intact deck end abutments.
  for u0,u1 in ((lo[u]+5.0,lo[u]+19.0),(hi[u]-19.0,hi[u]-5.0)):
   v0,v1=lo[v]+curb_w+4.0,hi[v]-curb_w-4.0
   x0,y0,x1,y1=rect_uv(u0,u1,v0,v1)
   if not _rect_in_poly_xy(x0,y0,x1,y1,poly,margin=2.0):continue
   bx,by=(1.4,2.4) if along_x else (2.4,1.4)
   _add_chamfer_pad(out,x0,y0,x1,y1,z_deck,z_deck+.22,bx,by,'bridge_steel','bridge_steel_dark',pid,groups,'bridge_apron_plate')
   n_bolts=min(10,max(4,int((v1-v0)/55.0)))
   uc=(u0+u1)*.5
   for b in range(n_bolts):
    vc=v0+(v1-v0)*(b+.5)/n_bolts
    bx0,by0,bx1,by1=rect_uv(uc-2.6,uc+2.6,vc-2.6,vc+2.6)
    _add_chamfer_pad(out,bx0,by0,bx1,by1,z_deck+.22,z_deck+.32,.7,.7,'bridge_steel_dark','bridge_steel',pid,groups,'bridge_apron_bolt')
  # 4. Demolished Bridge 114 blast-spall scorch zones, shattered concrete chunks, exposed broken rebar stubs,
  #    and Round 32 fractured concrete slab edge lips & twisted steel girder flange relief along broken inner edges.
  if base['shape_index']==114:
   if pid==12947:
    blast_pts=((-740.0,220.0),(-540.0,110.0),(-490.0,-45.0),(-545.0,-215.0))
    break_edges=(((-700.0,300.0),(-450.0,150.0)),((-450.0,150.0),(-400.0,-50.0)),((-400.0,-50.0),(-460.0,-300.0)))
    girder_specs=((-438.4,-210.0,0.16),(-404.8,-70.0,-0.19),(-430.0,70.0,0.14),(-550.0,210.0,-0.17))
    inward_sign=-1.0
   else:
    blast_pts=((780.0,-215.0),(495.0,-85.0),(365.0,85.0),(745.0,215.0))
    break_edges=(((750.0,-300.0),(400.0,-100.0)),((400.0,-100.0),(250.0,100.0)),((250.0,100.0),(700.0,300.0)))
    girder_specs=((592.5,-210.0,-0.18),(377.5,-70.0,0.15),(272.5,70.0,-0.14),(497.5,210.0,0.19))
    inward_sign=1.0
   for bx_c,by_c in blast_pts:
    flat_patch(bx_c-75.0,bx_c+55.0,by_c-60.0,by_c+60.0,.09,'bridge_blast_char','bridge_blast_scorch')
    for dx_r,dy_r in ((-28.0,-22.0),(12.0,18.0),(-8.0,34.0)):
     rx0,ry0,rx1,ry1=bx_c+dx_r-18.0,by_c+dy_r-3.5,bx_c+dx_r+18.0,by_c+dy_r+3.5
     if _rect_in_poly_xy(rx0,ry0,rx1,ry1,poly,margin=2.0):
      _add_chamfer_pad(out,rx0,ry0,rx1,ry1,z_deck+.09,z_deck+.30,2.2,1.1,'bridge_steel_dark','bridge_steel',pid,groups,'bridge_broken_rebar')
    cx0,cy0,cx1,cy1=bx_c-22.0,by_c-16.0,bx_c+22.0,by_c+16.0
    if _rect_in_poly_xy(cx0,cy0,cx1,cy1,poly,margin=2.0):
     _add_chamfer_pad(out,cx0,cy0,cx1,cy1,z_deck+.09,z_deck+.28,4.0,3.5,'bridge_edge','bridge_blast_char',pid,groups,'bridge_spall_chunk')
   for (ax,ay),(bx_e,by_e) in break_edges:
    dx,dy=bx_e-ax,by_e-ay;seg_len=math.hypot(dx,dy)
    tx,ty=dx/seg_len,dy/seg_len;inx,iny=ty,-tx
    for frac in (0.28,0.72):
     mx=ax+dx*frac;my=ay+dy*frac
     hl_lip=min(42.0,seg_len*.19)
     _add_angled_chamfer_pad(out,mx+inx*16.0,my+iny*16.0,tx,ty,hl_lip,9.5,z_deck+.09,z_deck+.31,3.2,2.8,'bridge_concrete_3','bridge_blast_char',pid,groups,'bridge_fracture_lip',poly,margin=2.0)
     _add_angled_chamfer_pad(out,mx+inx*33.0,my+iny*33.0,tx,ty,hl_lip*.72,7.0,z_deck+.09,z_deck+.24,2.8,2.2,'bridge_blast_char','bridge_edge',pid,groups,'bridge_fracture_spall',poly,margin=2.0)
   for x_edge,yg,ang in girder_specs:
    tx,ty=math.cos(ang),math.sin(ang)
    gcx=x_edge+inward_sign*64.0
    _add_angled_chamfer_pad(out,gcx,yg,tx,ty,44.0,7.5,z_deck+.10,z_deck+.31,3.0,1.6,'bridge_steel','bridge_steel_dark',pid,groups,'bridge_twisted_girder_flange',poly,margin=2.5)
    _add_angled_chamfer_pad(out,gcx,yg,tx,ty,40.0,2.6,z_deck+.30,z_deck+.34,2.0,.7,'bridge_steel_dark','bridge_steel',pid,groups,'bridge_twisted_girder_web',poly,margin=2.5)

def clip(poly,axis,value,above):
 out=[]
 for a,b in zip(poly,poly[1:]+poly[:1]):
  da=(a[axis]-value)*(1 if above else -1);db=(b[axis]-value)*(1 if above else -1)
  if da>=0:out.append(a)
  if (da>=0)!=(db>=0):
   f=da/(da-db);out.append([a[k]+f*(b[k]-a[k]) for k in range(3)])
 return out

def geometry(base,master=False):
 model=copy.deepcopy(base);out=[];flag_written=False
 for t in base['triangles']:
  if base['shape_index']==47 and t['source_primitive']==4915:
   if not flag_written:
    source=next(p for p in base['source_primitives'] if p['id']==4915)
    if source['prefix_bytes']!=[27,1,1]:raise ValueError('Original white hangar flag changed')
    outer=source['vertices'];lo,hi=bounds(outer).values()
    # Cloth and its hem partition the exact original plane. The old lamp
    # inset and metal cladding grid made this sheet read as a rigid sign.
    inner=[[p[0]+(3 if p[0]==lo[0] else -3),p[1],
            p[2]+(3 if p[2]==lo[2] else -3)] for p in outer]
    add_face(out,inner,'bridge_flag_cloth',4915,t['source_groups'],'bridge_flag_field')
    for i in range(4):
     j=(i+1)%4
     add_face(out,[outer[i],outer[j],inner[j],inner[i]],'bridge_flag_hem',4915,t['source_groups'],'bridge_flag_hem')
    flag_written=True
   continue
  if t['material'] in ('lamp','glass','optic'):
   out.append(copy.deepcopy(t));continue
  pts=t['vertices'];n=[(pts[1][1]-pts[0][1])*(pts[2][2]-pts[0][2])-(pts[1][2]-pts[0][2])*(pts[2][1]-pts[0][1]),(pts[1][2]-pts[0][2])*(pts[2][0]-pts[0][0])-(pts[1][0]-pts[0][0])*(pts[2][2]-pts[0][2]),(pts[1][0]-pts[0][0])*(pts[2][1]-pts[0][1])-(pts[1][1]-pts[0][1])*(pts[2][0]-pts[0][0])]
  axes=[k for k in range(3) if k!=max(range(3),key=lambda k:abs(n[k]))]
  source=next(p for p in base['source_primitives'] if p['id']==t['source_primitive'])
  spans={k:max(v[k] for v in source['vertices'])-min(v[k] for v in source['vertices']) for k in axes}
  u,v=sorted(axes,key=lambda k:spans[k],reverse=True)
  lo={k:min(p[k] for p in source['vertices']) for k in axes};hi={k:max(p[k] for p in source['vertices']) for k in axes}
  if min(spans.values())<.001:out.append(copy.deepcopy(t));continue
  hangar=base['shape_index']==47
  # Hangar cladding has broad ribbed sheets rather than a masonry-like grid.
  nu=min(24,max(4,int(spans[u]/(150 if not hangar else 140))));nv=(2 if hangar else min(6,max(2,int(spans[v]/180))))
  for j in range(nu):
   a=lo[u]+spans[u]*j/nu;b=lo[u]+spans[u]*(j+1)/nu
   for k in range(nv):
    c=lo[v]+spans[v]*k/nv;d=lo[v]+spans[v]*(k+1)/nv
    # Closed joint strips retain coverage instead of cutting source gaps.
    wu=min(1.4,(b-a)*.035);wv=min(1.2,(d-c)*.035)
    for A,B,C,D,joint in ((a,a+wu,c,d,True),(b-wu,b,c,d,True),(a+wu,b-wu,c,c+wv,True),(a+wu,b-wu,d-wv,d,True),(a+wu,b-wu,c+wv,d-wv,False)):
     poly=pts
     for axis,val,above in ((u,A,True),(u,B,False),(v,C,True),(v,D,False)):
      poly=clip(poly,axis,val,above)
      if len(poly)<3:break
     if len(poly)<3:continue
     if hangar:
      mat='bridge_hangar_seam' if joint else 'bridge_hangar_door' if t['material']=='door' else 'bridge_roof_sheet' if t['material']=='roof' else 'bridge_hangar_sheet'
     else:mat='bridge_seal' if joint else 'bridge_concrete_'+str((j+2*k)%4)
     try:add_face(out,poly,mat,t['source_primitive'],t['source_groups'],'bridge_expansion_joint' if joint else 'bridge_cladding_panel' if hangar else 'bridge_cast_deck_panel')
     except ValueError:
      if sum(area2([poly[0],poly[q],poly[q+1]]) for q in range(1,len(poly)-1))>1e-6:raise
 if base['shape_index']==47:
  for triangle in out:
   expected=HANGAR_NORMAL.get(triangle['source_primitive'])
   if expected is None:continue
   a,b,c=triangle['vertices']
   n=[(b[1]-a[1])*(c[2]-a[2])-(b[2]-a[2])*(c[1]-a[1]),
      (b[2]-a[2])*(c[0]-a[0])-(b[0]-a[0])*(c[2]-a[2]),
      (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])]
   if n[0]*expected[0]+n[1]*expected[1]+n[2]*expected[2]<0:
    triangle['vertices']=[a,c,b]
  # Round 28: Anchor the floating white cloth hangar flag (pid=4915) to the rear gable peak (pid=4875)
  # with a 3D steel flagpole mast, base plinth & finial cap (placed after HANGAR_NORMAL so 3D normals stay outward).
  from tools.build_pc_tactical_vehicles import box,tube
  rear_gable=[dict(next(p for p in base['source_primitives'] if p['id']==4875),
                   groups=[g['offset'] for g in base['groups'] if 4875 in g['primitive_pointers']])]
  box(out,rear_gable,[-10.0,1266.0,392.0],[10.0,1279.5,412.0],'bridge_steel_dark','hangar_flagpole_plinth')
  tube(out,rear_gable,[0.0,1275.2,400.0],[0.0,1275.2,645.2],4.2,'bridge_steel','hangar_flagpole_mast',6)
  box(out,rear_gable,[-6.0,1269.5,644.0],[6.0,1279.8,650.0],'bridge_steel_dark','hangar_flagpole_finial')
  if master:
   _add_hangar_master_details(out,base)
 else:
  if master:
   _add_deck_master_details(out,base)
  for triangle in out:
   a,b,c=triangle['vertices']
   z=(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
   if z*DECK_NORMAL_Z[triangle['source_primitive']]<0:
    triangle['vertices']=[a,c,b]
 model['triangles']=out;model['source_passthrough']=[];model['bounds']=bounds([v for t in out for v in t['vertices']]);validate_model(model)
 if not master and len(out)>8192:raise ValueError('Bridge authored allowance')
 for key in (*REGISTRY_FIELDS,'source_bounds','status'):
  if model[key]!=base[key]:raise ValueError('Bridge source metadata '+key)
 return model
