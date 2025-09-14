pico-8 cartridge // http://www.pico-8.com
version 43
__lua__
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

  -- croc mouth vs player
  if p.inv<=0 then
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
    -- if not placed, skip; we tried enough times
  end
end

function update_gators()
  local cr = c_chase_tiles*tile
  for g in all(gators) do
    -- choose behavior: chase if within radius
    local pcx,pcy = p.x+4,p.y+4
    local gcx,gcy = g.x+8,g.y+8
    local d = dist(pcx,pcy,gcx,gcy)

    if d <= cr then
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
    g.x=move_x(g.x,g.y,mvx,g.w,g.h)
    g.y=move_y(g.x,g.y,mvy,g.w,g.h)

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

function place_obstacles(pct, ax,ay, bx,by)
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
    if mget(tx,ty)==0 and not (tx==iax and ty==iay) and not (tx==ibx and ty==iby) then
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

  -- interior obstacles ~5%, avoid tiles right inside openings
  place_obstacles(0.05, ex1,ey1, ex2,ey2)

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
end

function hit_exit_tile()
  local ex=exit_tx*tile
  local ey=exit_ty*tile
  return aabb_overlap(p.x,p.y,p.w,p.h, ex,ey,tile,tile)
end

function aabb_overlap(x1,y1,w1,h1,x2,y2,w2,h2)
  return not (x1+w1<=x2 or x2+w2<=x1 or y1+h1<=y2 or y2+h2<=y1)
end

__gfx__
00000000009990404455445500000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0000000099909aa05544554400000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0070070099999a4a4455445500000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00077000004494895544554400000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0007700009aa49a84455445500000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0070070009aa49805544554400000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000009a94084455445500000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00000000079079005544554400000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0000000000000000000000bbb0000000000000030000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0000000000000000000000bbb0000000000000b3b000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0000000000000000000000bbb0000000000000b3b000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0000000000000000000003bbb3000000000000b3b000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000000000000000000000bbbbb000000000000b3b000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
0000000300030000000000bbb000000000003bb3bb30000000003000030000000000000000000000000000000000000000000000000000000000000000000000
0003b00b000b0000000000b3b0000000000000b3b00000000000b0000b00b3000000000000000000000000000000000000000000000000000000000000000000
bbbbbbbbbbbbbbb000003bb3bb300000000000b3b00000000bbbbbbbbbbbbbbb0000000000000000000000000000000000000000000000000000000000000000
bbbbbb3333333333000000b3b0000000000000b3b0000000333333333333bbbb0000000000000000000000000000000000000000000000000000000000000000
bbbbbbbbbbbbbbb0000000b3b0000000000000b3b00000000bbbbbbbbbbbbbbb0000000000000000000000000000000000000000000000000000000000000000
0003b00b000b0000000000b3b000000000003bb3bb3000000000b0000b00b3000000000000000000000000000000000000000000000000000000000000000000
000000030003000000003bb3bb300000000000b3b000000000003000030000000000000000000000000000000000000000000000000000000000000000000000
0000000000000000000000b3b000000000000bbbbb00000000000000000000000000000000000000000000000000000000700000000000000000000000000000
0000000000000000000000b3b0000000000003bbb300000000000000000000000000000000000000000000000070000000679990000000000000000000000000
0000000000000000000000b3b0000000000000bbb000000000000000000000000000000000000000000000090070000000690999799000000000000000000000
00000000000000000000000300000000000000bbb000000000000000000000000000000000000000000000979999999000097979779000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000090000000000000977977799909094976999000000000000000000000
0000000000000000000000000000000000000000000000000000000000000000000000009997999999999999999999999999a444960000000000000000000000
000000000000000000000000000000000000000000000000000000000000000000000000999999797ffffffffffff9f99a99a400000000000000000000000000
0000000000000000000000000000000000000000000000000000000000000000000000000000099999ff099900ffff9900aa0000000000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000000000000000009f99000009900000000000000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000000000000000009ca9900009900000000000000000000000000000000
0000000000000000000000000000000000000000000000000000000000000000000000000000000000000c949990006960000000000000000000000000000000
000000000000000000000000000000000000000000000000000000000000000000000000000000000000099f9990066660000000000000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000000000000000008c44900067766000000000000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000000000000000008499900050606000000000000000000000000000000
0000000000000000000000000000000000000000000000000000000000000000000000000000000000000c799000050706000000000000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000000000000000009979000000006000000000000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000000000000000009999000000000000000000000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000000000000000007999000000000000000000000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000000000000000007999900000000000000000000000000000000000000
00000000000000000000000000000000000000000000000000000000000000000000000000000000000000999997000000000000000000000000000000000000
