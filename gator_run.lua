-- rpg-lite with crocs + camera (pico-8)

-- ====== config ======
tile=8
scr_w=128
scr_h=128

map_w=16
map_h=16

-- player config
p_spr=1          -- 1x1 sprite index
p_speed=1.2      -- px/frame (@_update60)
p_blink_sec=2.5  -- invincibility duration after hit
p_blink_freq=6   -- frames per toggle

-- crocodile config
c_count=3       -- how many to spawn
c_speed=0.3      -- base wander speed (px/f)
c_chase_speed=0.8-- chase speed (px/f)
c_chase_tiles=3  -- chase radius in tiles
c_respawn_tries=600 -- max attempts to place each croc
c_avoid_spawn_tiles=6 -- no-spawn radius around player spawn

-- indominus rex config
ir_enabled=true
ir_speed=0.5
ir_chase_speed=0.7
ir_follow_tiles=6 -- chase radius in tiles
ir_respawn_tries=600
ir_avoid_spawn_tiles=8
-- sprite source rect (pixels) for facing right
ir_sx=71
ir_sy=19
ir_sw=108-71+1
ir_sh=40-19+1

-- wandering behavior
c_turn_min=30    -- frames until new wander dir (min)
c_turn_max=120   -- frames (max)
diag=0.7071      -- ヌ☉あ(1/2) for diagonal normalization

-- collision flags
-- flag 0 on a tile = solid
solid_flag=0

-- camera / deadzone
dz_m=32          -- px margin
cam_lerp=0.2

-- ====== state ======
p={
  x=64,y=64,w=8,h=8,sp=p_spr,
  inv=0,          -- invincibility frames left
  blink=0,        -- for draw toggle
  spawn_x=64,spawn_y=64
}
cam={x=0,y=0,tx=0,ty=0}
gators={} -- list of {x,y,w,h,dx,dy,spd,face,sp_tl,tw}
rex=nil   -- single indominus rex entity
safe_tx=4 -- safe area top-left tile x (centered later)
safe_ty=4 -- safe area top-left tile y (centered later)
safe_wt=4 -- safe area width in tiles
safe_ht=4 -- safe area height in tiles
exit_tx=0
exit_ty=0

function _init()
  -- ensure wall tile (2) is solid on flag 0
  fset(2, solid_flag, true)
  -- build first room and spawn actors
  generate_room()
end

function _update60()
  -- ===== player input =====
  local dx=(btn(1) and 1 or 0)-(btn(0) and 1 or 0)
  local dy=(btn(3) and 1 or 0)-(btn(2) and 1 or 0)
  if dx~=0 and dy~=0 then dx*=diag; dy*=diag end

  -- move with collision (axis-separable, clear helpers)
  p.x = move_x(p.x,p.y,dx*p_speed,p.w,p.h)
  p.y = move_y(p.x,p.y,dy*p_speed,p.w,p.h)

  -- invincibility / blink timers
  if p.inv>0 then
    p.inv-=1
    p.blink=(p.inv%p_blink_freq)<(p_blink_freq\2) and 1 or 0
  else
    p.blink=0
  end

  -- ===== crocs ai =====
  update_gators()
  update_rex()

  -- croc mouth vs player
  if p.inv<=0 and not player_in_safe() then
    for g in all(gators) do
      local mx,my=mouth_point(g)
      if point_hit_player(mx,my,3) then
        -- send to spawn + blink
        p.x,p.y=p.spawn_x,p.spawn_y
        p.inv=flr(p_blink_sec*60)
        p.blink=1
        break
      end
    end
  end

  -- rex body vs player (aabb)
  if p.inv<=0 and rex and not player_in_safe() then
    if aabb_overlap(p.x,p.y,p.w,p.h, rex.x,rex.y,rex.w,rex.h) then
      p.x,p.y=p.spawn_x,p.spawn_y
      p.inv=flr(p_blink_sec*60)
      p.blink=1
    end
  end

  -- hit exit -> new room
  if hit_exit_tile() then
    generate_room()
    return
  end

  -- fixed camera for single-room
  cam.x,cam.y,cam.tx,cam.ty=0,0,0,0
end

function _draw()
  cls()
  draw_map()

  -- draw gators first (behind player if you like)
  for g in all(gators) do
    local spri = g.sp_tl
    if g.face=="l" then spri=16
    elseif g.face=="u" then spri=18
    elseif g.face=="d" then spri=20
    else spri=22 end -- "r"
    spr(spri, g.x-flr(cam.x), g.y-flr(cam.y), 2,2)
    -- debug mouth point:
    -- local mx,my=mouth_point(g)
    -- circfill(mx-flr(cam.x), my-flr(cam.y), 2, 8)
  end

  -- draw indominus rex
  if rex then
    local flipx = (rex.face=="l") and true or false
    sspr(ir_sx,ir_sy,ir_sw,ir_sh, rex.x-flr(cam.x), rex.y-flr(cam.y), ir_sw, ir_sh, flipx, false)
  end

  -- draw player (blink hides it half the time)
  if p.blink==0 then
    spr(p.sp, p.x-flr(cam.x), p.y-flr(cam.y))
  end

  -- optional: show deadzone
  -- rect(dz_m,dz_m,scr_w-1-dz_m,scr_h-1-dz_m,11)
end

-- ===== gators =====

function spawn_gators()
  gators={}
  local avoid_r = c_avoid_spawn_tiles*tile
  for i=1,c_count do
    local placed=false
    for t=1,c_respawn_tries do
      local tx = flr(rnd(map_w-1))
      local ty = flr(rnd(map_h-1))
      -- ensure 2x2 area non-solid and within map
      if tx>=0 and ty>=0 and tx<map_w-1 and ty<map_h-1 then
        if not rect_blocked(tx*tile,ty*tile,16,16) then
          local gx,gy=tx*tile,ty*tile
          if dist(gx+8,gy+8,p.spawn_x+4,p.spawn_y+4) > avoid_r then
            if not overlap_safe(gx,gy,16,16) then
              local g={
                x=gx,y=gy,w=16,h=16,
                dx=0,dy=0,spd=c_speed,
                face="l",sp_tl=16,
                tw=flr(rnd(c_turn_max-c_turn_min))+c_turn_min
              }
              random_dir(g)
              add(gators,g)
              placed=true
              break
            end
          end
        end
      end
    end
    -- if not placed, skip; we tried enough times
  end
end

-- ===== indominus rex =====

function spawn_rex()
  if not ir_enabled then rex=nil return end
  rex=nil
  local avoid_r = ir_avoid_spawn_tiles*tile
  for t=1,ir_respawn_tries do
    local tx = 1+flr(rnd(14))
    local ty = 1+flr(rnd(14))
    local rw=ir_sw
    local rh=ir_sh
    local rx,ry=tx*tile,ty*tile
    if not rect_blocked(rx,ry,rw,rh) and not overlap_safe(rx,ry,rw,rh) then
      if dist(rx+rw/2,ry+rh/2,p.spawn_x+4,p.spawn_y+4) > avoid_r then
        rex={x=rx,y=ry,w=rw,h=rh,dx=0,dy=0,spd=ir_speed,face="r",tw=flr(rnd(c_turn_max-c_turn_min))+c_turn_min}
        random_dir(rex)
        break
      end
    end
  end
end

function update_rex()
  if not rex then return end
  local cr = ir_follow_tiles*tile
  local pcx,pcy = p.x+4,p.y+4
  local rcx,rcy = rex.x+rex.w/2,rex.y+rex.h/2
  local d = dist(pcx,pcy,rcx,rcy)
  local in_safe = player_in_safe()
  if d <= cr and not in_safe then
    local vx=pcx-rcx
    local vy=pcy-rcy
    local m=abs(vx)+abs(vy)
    if m>0 then vx/=m; vy/=m end
    rex.dx,rex.dy=vx,vy
    rex.spd=ir_chase_speed
    rex.tw=max(rex.tw-1,0)
  else
    rex.spd=ir_speed
    rex.tw-=1
    if rex.tw<=0 then rex.tw=flr(rnd(c_turn_max-c_turn_min))+c_turn_min; random_dir(rex) end
  end
  local mvx=rex.dx*rex.spd
  local mvy=rex.dy*rex.spd
  -- ignore walls, but do not enter safe area
  local prevx,prevy=rex.x,rex.y
  rex.x+=mvx
  if overlap_safe(rex.x,rex.y,rex.w,rex.h) then rex.x=prevx end
  rex.y+=mvy
  if overlap_safe(rex.x,rex.y,rex.w,rex.h) then rex.y=prevy end
  local max_x=map_w*tile-rex.w
  local max_y=map_h*tile-rex.h
  rex.x=mid(rex.x,0,max_x)
  rex.y=mid(rex.y,0,max_y)
  rex.face = (mvx<0) and "l" or ((mvx>0) and "r" or rex.face)
end

function update_gators()
  local cr = c_chase_tiles*tile
  for g in all(gators) do
    -- choose behavior: chase if within radius
    local pcx,pcy = p.x+4,p.y+4
    local gcx,gcy = g.x+8,g.y+8
    local d = dist(pcx,pcy,gcx,gcy)
    local in_safe = player_in_safe()

    if d <= cr and not in_safe then
      -- chase vector toward player
      local vx=pcx-gcx
      local vy=pcy-gcy
      local m=abs(vx)+abs(vy)
      if m>0 then
        vx/=m; vy/=m
      end
      g.dx,g.dy=vx,vy
      g.spd=c_chase_speed
      g.tw=max(g.tw-1,0) -- still tick the timer
    else
      -- wander
      g.spd=c_speed
      g.tw-=1
      if g.tw<=0 then
        g.tw=flr(rnd(c_turn_max-c_turn_min))+c_turn_min
        random_dir(g)
      end
    end

    -- move with collision (axis separable)
    local mvx=g.dx*g.spd
    local mvy=g.dy*g.spd
    g.x=move_x_enemy(g.x,g.y,mvx,g.w,g.h)
    g.y=move_y_enemy(g.x,g.y,mvy,g.w,g.h)

    -- update facing by dominant axis
    if abs(mvx)>=abs(mvy) then
      g.face = (mvx<0) and "l" or (mvx>0 and "r" or g.face)
    else
      g.face = (mvy<0) and "u" or (mvy>0 and "d" or g.face)
    end
  end
end

function random_dir(g)
  -- 8-direction set with diag normalization
  local dirs={
    {-1,0},{1,0},{0,-1},{0,1},
    {-diag,-diag},{diag,-diag},{-diag,diag},{diag,diag}
  }
  local d=dirs[1+flr(rnd(#dirs))]
  g.dx,g.dy=d[1],d[2]
end

function mouth_point(g)
  -- center of leading edge based on facing
  if g.face=="l" then return g.x-1, g.y+8
  elseif g.face=="r" then return g.x+16, g.y+8
  elseif g.face=="u" then return g.x+8, g.y-1
  else return g.x+8, g.y+16 end -- "d"
end

function point_hit_player(mx,my,r)
  local pcx,pcy=p.x+4,p.y+4
  local dx=pcx-mx
  local dy=pcy-my
  return dx*dx+dy*dy <= r*r
end

-- ===== movement & collision =====

function move_x(x,y,dx,w,h)
  local nx=x+dx
  if not rect_blocked(nx,y,w,h) then x=nx end
  return x
end

function move_y(x,y,dy,w,h)
  local ny=y+dy
  if not rect_blocked(x,ny,w,h) then y=ny end
  return y
end

-- enemy movement that treats the safe tile as blocked
function move_x_enemy(x,y,dx,w,h)
  local nx=x+dx
  if not rect_blocked(nx,y,w,h) and not overlap_safe(nx,y,w,h) then x=nx end
  return x
end

function move_y_enemy(x,y,dy,w,h)
  local ny=y+dy
  if not rect_blocked(x,ny,w,h) and not overlap_safe(x,ny,w,h) then y=ny end
  return y
end

function rect_blocked(x,y,w,h)
  return pix_solid(x,y) or
         pix_solid(x+w-1,y) or
         pix_solid(x,y+h-1) or
         pix_solid(x+w-1,y+h-1)
end

function pix_solid(px,py)
  local tx=flr(px/tile)
  local ty=flr(py/tile)
  if tx<0 or ty<0 or tx>=map_w or ty>=map_h then
    return true
  end
  return tile_solid(tx,ty)
end

function tile_solid(tx,ty)
  local id=mget(tx,ty)
  return fget(id,solid_flag)
end

-- ===== camera =====

function update_camera_target()
  -- no-op (single fixed room)
  cam.tx,cam.ty=0,0
end

function draw_map()
  -- draw the 16x16 room at origin
  map(0,0,0,0,16,16)
end

-- ===== utils =====
function dist(x1,y1,x2,y2)
  local dx=x2-x1
  local dy=y2-y1
  return sqrt(dx*dx+dy*dy)
end

-- ===== room generation =====

function clear_room()
  for ty=0,15 do
    for tx=0,15 do
      mset(tx,ty,0)
    end
  end
end

function carve_walls()
  for i=0,15 do
    mset(i,0,2) mset(i,15,2)
    mset(0,i,2) mset(15,i,2)
  end
end

function pick_openings()
  -- pick distinct sides for entrance and exit
  local s1=flr(rnd(4))
  local s2=(s1+1+flr(rnd(3)))%4 -- ensure different
  local function pick_on_side(side)
    if side==0 then return 1+flr(rnd(14)),0 -- top
    elseif side==1 then return 1+flr(rnd(14)),15 -- bottom
    elseif side==2 then return 0,1+flr(rnd(14)) -- left
    else return 15,1+flr(rnd(14)) end -- right
  end
  local ax,ay=pick_on_side(s1)
  local bx,by=pick_on_side(s2)
  return ax,ay,bx,by,s1,s2
end

function place_obstacles(pct, ax,ay, bx,by, sx,sy, sw,sh)
  -- fill ~pct of interior with walls (tile 2)
  local interior=14*14
  local target=flr(interior*pct)
  local placed=0
  local tries=0
  -- tiles just inside the openings (to keep them clear)
  local function inner_of(x,y)
    if y==0 then return x,1 elseif y==15 then return x,14 elseif x==0 then return 1,y else return 14,y end
  end
  local iax,iay=inner_of(ax,ay)
  local ibx,iby=inner_of(bx,by)
  while placed<target and tries<2000 do
    tries+=1
    local tx=1+flr(rnd(14))
    local ty=1+flr(rnd(14))
    if mget(tx,ty)==0
      and not (tx==iax and ty==iay)
      and not (tx==ibx and ty==iby)
      and not (tx>=sx and tx<sx+sw and ty>=sy and ty<sy+sh) then
      mset(tx,ty,2)
      placed+=1
    end
  end
end

function generate_room()
  -- clear and build borders
  clear_room()
  carve_walls()

  -- entrance/exit
  local ex1,ey1,ex2,ey2,s1,s2=pick_openings()
  -- carve openings
  mset(ex1,ey1,0)
  mset(ex2,ey2,0)
  exit_tx,exit_ty=ex2,ey2

  -- safe area near center (ensure interior)
  safe_tx=8 safe_ty=8
  safe_tx=mid(safe_tx,1,14)
  safe_ty=mid(safe_ty,1,14)

  -- compute centered safe area within interior bounds
  safe_tx=flr((map_w-safe_wt)/2)
  safe_ty=flr((map_h-safe_ht)/2)
  safe_tx=mid(safe_tx,1,map_w-safe_wt-1)
  safe_ty=mid(safe_ty,1,map_h-safe_ht-1)

  -- interior obstacles ~5%, avoid tiles right inside openings and safe rectangle
  place_obstacles(0.05, ex1,ey1, ex2,ey2, safe_tx,safe_ty, safe_wt,safe_ht)

  -- place safe area: 8x8 sprites starting at index 48
  for ry=0,safe_ht-1 do
    for rx=0,safe_wt-1 do
      local id=48 + rx + 16*ry
      mset(safe_tx+rx, safe_ty+ry, id)
    end
  end

  -- place player just inside entrance
  local sx,sy=ex1,ey1
  if ey1==0 then sy=1 elseif ey1==15 then sy=14 elseif ex1==0 then sx=1 else sx=14 end
  p.x=sx*tile
  p.y=sy*tile
  p.spawn_x=p.x
  p.spawn_y=p.y
  p.inv=0 p.blink=0

  -- spawn crocodiles in new room
  spawn_gators()
  -- spawn indominus rex
  spawn_rex()
end

function hit_exit_tile()
  local ex=exit_tx*tile
  local ey=exit_ty*tile
  return aabb_overlap(p.x,p.y,p.w,p.h, ex,ey,tile,tile)
end

function aabb_overlap(x1,y1,w1,h1,x2,y2,w2,h2)
  return not (x1+w1<=x2 or x2+w2<=x1 or y1+h1<=y2 or y2+h2<=y1)
end

function safe_rect()
  return safe_tx*tile, safe_ty*tile, safe_wt*tile, safe_ht*tile
end

function overlap_safe(x,y,w,h)
  local sx,sy,sw,sh = safe_rect()
  return aabb_overlap(x,y,w,h,sx,sy,sw,sh)
end

function player_in_safe()
  return overlap_safe(p.x,p.y,p.w,p.h)
end
