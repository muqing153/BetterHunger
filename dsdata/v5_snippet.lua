
-- ============ INJECTED v5: hook after entering world ============
do
  -- realtimeSinceStartup TTL cache: avoid repeated config file reads in hot timers
  local function rt()
    local ok,v=pcall(function() return CS.UnityEngine.Time.realtimeSinceStartup end)
    if ok and v then return tonumber(v) or 0 end
    return os.time()
  end
  local function dp() local ok,v=pcall(function() return CS.UnityEngine.Application.persistentDataPath end); return ok and v end
  local CACHE={logT=-1e9,logV=true,cfg={}}
  local function logOn()
    local t=rt()
    if (t-CACHE.logT)<1.0 then return CACHE.logV end
    CACHE.logT=t
    local d=dp(); if not d then CACHE.logV=true; return true end
    local txt; pcall(function() txt=CS.System.IO.File.ReadAllText(d.."/logcfg.ini") end)
    local v=true
    if txt and txt:find("log%s*=%s*0") then v=false end
    CACHE.logV=v
    return v
  end
  local function P(...)
    if not logOn() then return end
    local t={} for i=1,select('#',...) do t[i]=tostring(select(i,...)) end
    if RLog then RLog("[YA] "..table.concat(t," ")) end
  end
  local function DBG(line)
    local d=dp(); if not d then return end
    pcall(function()
      local f=d.."/ya_dbg.txt"; local old=""
      pcall(function() old=CS.System.IO.File.ReadAllText(f) end)
      CS.System.IO.File.WriteAllText(f,(old or "")..line.."\n")
    end)
  end
  local function cfg(path,key,default)
    local d=dp(); if not d then return default end
    local txt; pcall(function() txt=CS.System.IO.File.ReadAllText(d.."/"..path) end)
    if not txt then return default end
    local v=txt:match(key.."%s*=%s*([%w%-%.]+)")
    return v or default
  end
  -- 1s TTL: App toggles take effect within 1s without per-frame file reads
  local function cfgCached(path,key,default)
    local k=path.."|"..key
    local e=CACHE.cfg[k]
    local t=rt()
    if e and (t-e.t)<1.0 then return e.v end
    local v=cfg(path,key,default)
    CACHE.cfg[k]={t=t,v=v}
    return v
  end
  -- API for imported Lua modules: YA.log / YA.cfg / YA.persistentDataPath
  _G.YA=_G.YA or {}
  YA.log=function(...) P(...) end
  YA.cfg=function(path,key,default) return cfgCached(path,key,default) end
  YA.persistentDataPath=dp
  local function fileExists(path)
    local d=dp(); if not d then return false end
    local ok,v=pcall(function() return CS.System.IO.File.Exists(d.."/"..path) end)
    return ok and v
  end

  -- ===== 护符自动充能（进世界后启动定时器）=====
  local chargeStarted=false
  local function startChargeLoop()
    if chargeStarted then return end
    chargeStarted=true
    DBG("charge_started")
    local PREFAB="yellowamulet"; local FUEL="nightmarefuel"; local MAXUSE=100
    local COOLDOWN=5.0; local VERIFY=3.0; local MAXFAIL=3
    local lastSend=0; local pending=nil; local fails=0; local disabled=false
    local function nowT() local ok,v=pcall(function() return CS.UnityEngine.Time.time end); return ok and v or 0 end
    local function bd() return GameApp.Instance and GameApp.Instance.GameData and GameApp.Instance.GameData.Self and GameApp.Instance.GameData.Self.BagData end
    local function findA(b) local eq=b:GetInventory(Bag_Type.Equipbag); if eq and eq.ItemLst then for i=0,eq.ItemLst.Count-1 do local it=eq.ItemLst[i]; if it and it.Prefab==PREFAB then return it end end end end
    local function fuels(b) local l={}; local inv=b:GetInventory(Bag_Type.Inventorybag); if inv and inv.ItemLst then for i=0,inv.ItemLst.Count-1 do local it=inv.ItemLst[i]; if it and it.Prefab==FUEL and (it.Count==nil or (tonumber(it.Count) or 1)>0) then l[#l+1]=it end end end; return l end
    local function send1(a,fo) local ok,e=pcall(function() local r=Starve.Client_Play_Action_Req(); r.TargetObjId=a.ItemObjId; r.CondItemObjId=fo; r.ActionType=Starve.Com_Actions.Addnightmarefuel; SendNetMsg(ClientMessageID.ClientPlayActionReq,r) end); if not ok then P("send err",e) end; return ok end
    local function scan()
      if disabled then return end
      pcall(function()
        local b=bd(); if not b then return end
        local a=findA(b); if not a then pending=nil; return end
        local th=tonumber(cfgCached("yacharge.ini","threshold",50)) or 50
        local cnt=tonumber(cfgCached("yacharge.ini","count",1)) or 1
        if tonumber(cfgCached("yacharge.ini","enabled",1))==0 then return end
        local ul=tonumber(a.UseLeft) or 0; local pct=ul/MAXUSE; local t=nowT()
        if pending then
          if ul>pending.before then P("充能成功",pending.before,"->",ul); pending=nil; fails=0; lastSend=t; return
          elseif (t-pending.sentTime)<VERIFY then return
          else fails=fails+1; pending=nil; if fails>=MAXFAIL then disabled=true; P("停用自动充能") end; return end
        end
        if pct>=th/100 then return end
        if (t-lastSend)<COOLDOWN then return end
        local fs=fuels(b); local avail=0; for _,it in ipairs(fs) do avail=avail+(tonumber(it.Count) or 1) end
        local toAdd=math.min(cnt,avail); if toAdd<=0 then return end
        local sent=0
        for _,it in ipairs(fs) do local q=tonumber(it.Count) or 1; for _=1,q do if sent>=toAdd then break end; send1(a,it.ItemObjId); sent=sent+1 end; if sent>=toAdd then break end end
        lastSend=t; pending={sentTime=t,before=ul}; P("耐久",string.format("%.0f%%",pct*100),"<",th,"发送x",sent)
      end)
    end
    pcall(function() CS.XTimerManager.Instance:AddTimer("YAAutoCharge", function() scan() end, 1, 100000) end)
    scan()
    P("护符自动充能已启动")
    -- 核心寻路自测（仅当存在 ya_pathtest.ini）
    if fileExists("ya_pathtest.ini") then
      pcall(function()
        local Host=GameApp.Instance.GameData.Self.PlayerSelf
        if Host and Host.Skin and Host.State then
          local sp=Host.Skin.Position
          local tgt=CS.UnityEngine.Vector3(sp.x+2.0, sp.y, sp.z)
          local info=CS.HeroPathfindingInfo(); info.ArriveRd=1.0; info.EndPos=tgt
          Host.State:OnHeroPathfinding(info)
          DBG(string.format("SELFTEST_SENT start=(%.2f,%.2f) tgt=(%.2f,%.2f)",sp.x,sp.z,tgt.x,tgt.z))
          pcall(function()
            CS.XTimerManager.Instance:AddTimer("YAPTPoll", function()
              pcall(function()
                local h=GameApp.Instance.GameData.Self.PlayerSelf
                if h and h.Skin then local p=h.Skin.Position; DBG(string.format("POS=(%.2f,%.2f)",p.x,p.z)) end
              end)
            end,1,10)
          end)
        else DBG("SELFTEST no host") end
      end)
    end
  end

  -- ===== 大地图点击寻路（挂到大地图面板实例）=====
  local function addPathListener(panel)
    if not panel or panel._yaPathHooked then return end
    if not panel.ui_minimap_com then DBG("path_no_comp"); return end
    panel._yaPathHooked=true
    local comp=panel.ui_minimap_com
    local downX,downY,moved
    pcall(function()
      comp.onTouchBegin:Add(function(ctx)
        moved=false
        local ip=ctx and ctx.inputEvent and ctx.inputEvent.position
        if ip then downX,downY=ip.x,ip.y else downX,downY=nil,nil end
      end)
    end)
    pcall(function()
      comp.onTouchMove:Add(function(ctx)
        if downX==nil then return end
        local ip=ctx and ctx.inputEvent and ctx.inputEvent.position
        if ip and (math.abs(ip.x-downX)>20 or math.abs(ip.y-downY)>20) then moved=true end
      end)
    end)
    pcall(function()
      comp.onTouchEnd:Add(function(ctx)
        local wm=moved; moved=nil
        if wm then DBG("path_drag_ignored"); return end
        if downX==nil then DBG("path_no_down"); return end
        downX,downY=nil,nil
        local ok1,showing=pcall(function() return uiMgr:IsShowing(UI_Tag.MiniMapWnd) end)
        if not(ok1 and showing) then DBG("path_map_not_shown"); return end
        if tonumber(cfg("autopath.ini","enabled",1))==0 then DBG("path_disabled"); return end
        local ip=ctx and ctx.inputEvent and ctx.inputEvent.position
        if not ip then DBG("path_no_inputpos"); return end
        pcall(function()
          local sp=ip
          local layer0=panel.ui_layer0 or comp:GetChild("layer0")
          if not layer0 then DBG("path_no_layer0"); return end
          local layerPos=layer0:GlobalToLocal(sp)
          local miniMap=panel.MiniMap
          if not miniMap then
            miniMap=GameApp.Instance.LevelManager and GameApp.Instance.LevelManager.WorldMap and GameApp.Instance.LevelManager.WorldMap.MiniMap
          end
          if not miniMap then DBG("path_no_minimap"); return end
          local wp=miniMap:Mini2WorldPos(layerPos)
          if not wp then DBG("path_no_worldpos"); return end
          local Host=GameApp.Instance.GameData.Self.PlayerSelf
          if not Host or not Host.State then DBG("path_no_host"); return end
          local info=CS.HeroPathfindingInfo(); info.ArriveRd=1.5; info.EndPos=wp
          Host.State:OnHeroPathfinding(info)
          P("大地图点击寻路 ->",string.format("(%.1f,%.1f)",wp.x,wp.z))
          DBG(string.format("PATHTAP sp=(%.1f,%.1f) wp=(%.1f,%.1f)",sp.x,sp.y,wp.x,wp.z))
        end)
      end)
    end)
    DBG("path_mounted")
    P("大地图点击寻路 已挂载")
  end

  local YAPath = {active=false, world=nil, panel=nil, segs=nil, pts=nil, cum=nil, timer=false, hideIdx=1, lastHero=nil}
local YA_LINE_URL = "ui://SandBox/AdventureShopUnLockLineItem"
local YA_STEP = 16
local YA_MAXSEG = 40
local YA_THICK = 7
local YA_REACH_TOL = 6.0
local function yaDist(a,b) local dx=a.x-b.x; local dy=a.y-b.y; return math.sqrt(dx*dx+dy*dy) end
local function yaAngle(dy,dx) if math.atan2 then return math.deg(math.atan2(dy,dx)) end return math.deg(math.atan(dy,dx)) end
local function yaClearSegs()
if YAPath.segs then
for _,seg in ipairs(YAPath.segs) do
pcall(function() seg.visible=false; seg:RemoveFromParent(); UIObjPool:ReturnObject(seg) end)
end
end
YAPath.segs={}
YAPath.hideIdx=1
YAPath.layer=nil
end
local function yaMiniMap(panel)
local mm=panel and panel.MiniMap
if mm then return mm end
local lm=GameApp.Instance.LevelManager
return lm and lm.WorldMap and lm.WorldMap.MiniMap
end
-- ===== 沙盒世界地图：按瓦片渐进导出（含未探索区域），不再抓渲染纹理 =====
local YAMap = {
  started=false, worldKey="", w=0, h=0, x0=0, y0=0, scale=1,
  mode="none", strategy="none", done=false, timer=false,
  nextRow=1, rows={}, types={}, typeMap={}, ntype=0,
  getterObj=nil, getterName=nil, getterArg=1, batch=4, interval=0.8
}
local YA_MAP_FILE = "ya_tiles.txt"
local YA_MAP_PROBE = "ya_mapprobe.txt"

local function yaInSandbox()
  local ok=false
  pcall(function()
  local m=GameApp.Instance.GameData.CurLevelData.CurPlayModel
  if m==Starve.WorldType.WorldCommon or m==Starve.WorldType.WorldPersonal then ok=true end
  end)
  if not ok then
  pcall(function()
  local cm=require("Model.CommonConditionModel")
  if cm and cm.IsInSandbox and cm.IsInSandbox()==true then ok=true end
  end)
  end
  return ok
end

local function yaTypeId(name)
  if name==nil then return 0 end
  name=tostring(name)
  if name=="" then return 0 end
  local id=YAMap.typeMap[name]
  if id then return id end
  id=YAMap.ntype+1
  YAMap.ntype=id
  YAMap.typeMap[name]=id
  YAMap.types[id]=id.."|"..name
  return id
end

local function yaNorm(v)
  if v==nil then return 0 end
  if type(v)=="number" then
  local n=math.floor(v)
  if n<0 then n=0 end
  return n
  end
  if type(v)=="boolean" then return v and 2 or 1 end
  if type(v)=="string" then return yaTypeId(v) end
  local fields={"Name","Prefab","Type","Id","TileType","GroundType","Biome","Turf","index","Index"}
  for _,f in ipairs(fields) do
  local ok,x=pcall(function() return v[f] end)
  if ok and x~=nil then
  if type(x)=="number" then return math.floor(x) end
  if type(x)=="string" then return yaTypeId(x) end
  if type(x)=="boolean" then return x and 1 or 2 end
  end
  end
  local ok,s=pcall(function() return tostring(v) end)
  if ok and s and s~="" then return yaTypeId(s) end
  return 0
end

local function yaPlausible(v)
  if v==nil then return false end
  local t=type(v)
  if t=="number" or t=="string" or t=="boolean" then return true end
  local fields={"Name","Prefab","Type","Id","TileType","GroundType","Biome","Turf","index","Index"}
  for _,f in ipairs(fields) do
  local ok,x=pcall(function() return v[f] end)
  if ok and x~=nil and type(x)~="userdata" then return true end
  end
  return false
end

-- 候选调用形式：整数瓦片坐标 / Vector2 / Vector3 / 乘上 TileSize 的世界坐标
local YA_ARG = {
  function(x,y) return x,y end,
  function(x,y) return CS.UnityEngine.Vector2(x,y) end,
  function(x,y) return CS.UnityEngine.Vector3(x,0,y) end,
  function(x,y,s) return CS.UnityEngine.Vector3(x*s,0,y*s) end
}
local YA_TILE_METHODS = {
  "GetTileType","GetTile","GetTileId","GetTileInfo","GetTilePrefab",
  "GetTerrain","GetTerrainType","GetGroundType","GetMapTile","GetBiome","GetTurf"
}
local YA_OCEAN_METHODS = {"IsOcean","IsWater","IsSea","OceanAt"}

local function yaCall(obj, name, args)
  local fn
  if not pcall(function() fn=obj[name] end) or fn==nil then return nil end
  local ok,r=pcall(fn, obj, table.unpack(args))
  if ok then return r end
  ok,r=pcall(fn, table.unpack(args))
  if ok then return r end
  return nil
end

local function yaTryCandidate(obj, objName, methods, report, wantOcean)
  -- 用实际导出范围内的坐标探测：负瓦片坐标和中心点都要试，避免只认正坐标的接口被误选
  local samples = {
  {YAMap.x0+3, YAMap.y0+5},
  {math.floor(YAMap.w/2), math.floor(YAMap.h/2)},
  {0, 0}
  }
  for _,name in ipairs(methods) do
  for ai=1,4 do
  local hits=0
  for _,pt in ipairs(samples) do
  local ok,v=pcall(function()
  return yaCall(obj, name, {YA_ARG[ai](pt[1],pt[2],YAMap.scale)})
  end)
  if ok and yaPlausible(v) then hits=hits+1 end
  end
  if hits>0 then
  YAMap.getterObj=obj; YAMap.getterName=name; YAMap.getterArg=ai
  YAMap.mode=wantOcean and "ocean" or "type"
  YAMap.strategy=objName.."."..name.."(arg"..ai..") hits="..hits.."/"..#samples
  report[#report+1]="chosen="..YAMap.strategy.." mode="..YAMap.mode
  return true
  end
  end
  end
  return false
end

local function yaReflection(obj, label, report)
  local t
  if not pcall(function() t=obj:GetType() end) then
  report[#report+1]=label..".GetType FAILED"
  return
  end
  local function dump(getter, tag)
  local arr
  if not pcall(function() arr=getter(t) end) then return end
  local names={}
  pcall(function()
  for i=0,arr.Length-1 do
  local m=arr[i]
  if m and m.Name then names[#names+1]=tostring(m.Name) end
  end
  end)
  table.sort(names)
  for _,n in ipairs(names) do report[#report+1]=label.."."..tag.."."..n end
  end
  dump(function(x) return x:GetMethods() end,"M")
  dump(function(x) return x:GetFields() end,"F")
  dump(function(x) return x:GetProperties() end,"P")
end

local function yaMapHeader(done)
  return string.format("H|YAMAP2|%d|%d|%d|%d|%s|%d|%s|%s",
  YAMap.w, YAMap.h, YAMap.x0, YAMap.y0, YAMap.mode, done and 1 or 0,
  YAMap.worldKey, YAMap.strategy)
end

local function yaRLE(vals)
  local out={}
  local cur=vals[1]; local n=1
  for i=2,#vals do
  if vals[i]==cur then n=n+1
  else out[#out+1]=cur..":"..n; cur=vals[i]; n=1 end
  end
  out[#out+1]=cur..":"..n
  return table.concat(out,",")
end

local function yaMapFlush(done)
  local d=dp(); if not d then return end
  local lines={yaMapHeader(done)}
  for i=1,YAMap.ntype do lines[#lines+1]="T|"..YAMap.types[i] end
  for k=1,YAMap.h do
  local r=YAMap.rows[k]
  if r then lines[#lines+1]=r end
  end
  pcall(function() CS.System.IO.File.WriteAllText(d.."/"..YA_MAP_FILE, table.concat(lines,"\n").."\n") end)
end

local function yaMapStep()
  if not YAMap.started or YAMap.done then return end
  if not yaInSandbox() then return end
  if tonumber(cfgCached("yamap.ini","enabled",1))==0 then return end
  if YAMap.mode=="none" or not YAMap.getterObj then
  YAMap.done=true; yaMapFlush(true)
  return
  end
  for _=1,YAMap.batch do
  local y=YAMap.nextRow-1
  if y>=YAMap.h then YAMap.done=true; break end
  local vals={}
  for i=0,YAMap.w-1 do
  local x=YAMap.x0+i
  local ty=YAMap.y0+y
  local ok,id=pcall(function()
  local v=yaCall(YAMap.getterObj, YAMap.getterName, {YA_ARG[YAMap.getterArg](x,ty,YAMap.scale)})
  return yaNorm(v)
  end)
  vals[i+1]=ok and id or 0
  end
  YAMap.rows[YAMap.nextRow]="R|"..(YAMap.y0+y).."|"..YAMap.x0.."|"..yaRLE(vals)
  YAMap.nextRow=YAMap.nextRow+1
  end
  yaMapFlush(YAMap.done)
  DBG(string.format("maprows %d/%d", YAMap.nextRow-1, YAMap.h))
  if YAMap.done then P("沙盒地图导出完成 "..YAMap.w.."x"..YAMap.h) end
end

local function yaSandboxMapStart()
  if YAMap.started then return end
  if not yaInSandbox() then return end
  if tonumber(cfgCached("yamap.ini","enabled",1))==0 then return end
  local ok,wm=pcall(function() return GameApp.Instance.LevelManager.WorldMap.WorldMapManager end)
  if not ok or not wm then return end
  local wg
  pcall(function() wg=wm.worldGen end)
  local mb
  pcall(function() mb=wm.worldPainter and wm.worldPainter.mapBuild end)
  if not wg then return end

  local W,H=0,0
  pcall(function() W=math.floor(tonumber(wg.MapWidth) or 0); H=math.floor(tonumber(wg.MapHeight) or 0) end)
  if W<=0 or H<=0 then
  pcall(function() W=math.floor(tonumber(wm.MapWidth) or 0); H=math.floor(tonumber(wm.MapHeight) or 0) end)
  end
  if W<=0 or H<=0 then W,H=256,256 end
  if W>1024 then W=1024 end
  if H>1024 then H=1024 end

  for _,n in ipairs({"TileSize","tileSize","CellSize","TileScale","MapScale","GridSize","UnitSize","TileWidth"}) do
  local okv,v=pcall(function() return wg[n] end)
  if okv and tonumber(v) and tonumber(v)>0 then YAMap.scale=tonumber(v); break end
  end

  local wt="?"
  pcall(function() wt=tostring(GameApp.Instance.GameData.CurLevelData.CurPlayModel) end)
  local seed=""
  for _,n in ipairs({"Seed","WorldSeed","MapSeed","seed"}) do
  pcall(function() local v=wg[n]; if v~=nil then seed=tostring(v) end end)
  if seed~="" then break end
  end

  YAMap.w=W; YAMap.h=H
  YAMap.x0=-math.floor(W/2); YAMap.y0=-math.floor(H/2)
  YAMap.worldKey=wt.."/"..W.."x"..H.."/"..seed
  YAMap.batch=tonumber(cfgCached("yamap.ini","batch",4)) or 4
  YAMap.interval=tonumber(cfgCached("yamap.ini","interval",0.8)) or 0.8
  if YAMap.batch<1 then YAMap.batch=1 end
  if YAMap.batch>32 then YAMap.batch=32 end
  if YAMap.interval<0.2 then YAMap.interval=0.2 end

  YAMap.started=true; YAMap.done=false; YAMap.nextRow=1
  YAMap.rows={}; YAMap.types={}; YAMap.typeMap={}; YAMap.ntype=0
  YAMap.mode="none"; YAMap.strategy="none"

  local report={"YAMAP_PROBE 1", "world="..YAMap.worldKey,
  "size="..W.."x"..H.." x0="..YAMap.x0.." y0="..YAMap.y0.." scale="..YAMap.scale}
  yaReflection(wg,"worldGen",report)
  yaReflection(wm,"wm",report)
  if mb then yaReflection(mb,"mapBuild",report) end
  local found=false
  if wg then found=yaTryCandidate(wg,"worldGen",YA_TILE_METHODS,report,false) end
  if not found and mb then found=yaTryCandidate(mb,"mapBuild",YA_TILE_METHODS,report,false) end
  if not found and mb then found=yaTryCandidate(mb,"mapBuild",YA_OCEAN_METHODS,report,true) end
  if not found and wm then found=yaTryCandidate(wm,"wm",YA_OCEAN_METHODS,report,true) end
  if not found then report[#report+1]="chosen=NONE (send this file back to refine tile API)" end
  pcall(function() CS.System.IO.File.WriteAllText(dp().."/"..YA_MAP_PROBE, table.concat(report,"\n").."\n") end)

  yaMapFlush(false)
  P("沙盒地图渐进导出: "..W.."x"..H.." mode="..YAMap.mode.." "..YAMap.strategy)
  if not YAMap.timer then
  YAMap.timer=true
  pcall(function() CS.XTimerManager.Instance:AddTimer("YASandboxMap", function() pcall(yaMapStep) end, YAMap.interval, 100000) end)
  end
end

local function yaBuildMini(worldPts, panel)
local mm=yaMiniMap(panel); if not mm then return nil end
local raw={}
for _,w in ipairs(worldPts) do
local p=mm:WorldPos2MiniInt100(w)
raw[#raw+1]={x=p.x,y=p.y}
end
if #raw<2 then return nil end
local total=0
for k=2,#raw do total=total+yaDist(raw[k-1],raw[k]) end
if total<1 then return nil end
local step=YA_STEP
if total/YA_MAXSEG>step then step=total/YA_MAXSEG end
local pts={raw[1]}
for k=2,#raw do
local a,b=raw[k-1],raw[k]
local d=yaDist(a,b)
local n=math.max(1, math.floor(d/step))
for j=1,n do
local t=j/n
pts[#pts+1]={x=a.x+(b.x-a.x)*t, y=a.y+(b.y-a.y)*t}
end
end
local cum={0}
for k=2,#pts do cum[k]=cum[k-1]+yaDist(pts[k-1],pts[k]) end
return pts,cum
end
local function yaDrawSegs(panel, pts)
local layer=panel and panel.ui_layer0
if not layer then DBG("path_no_layer"); return end
if YAPath.layer~=layer then
yaClearSegs()
YAPath.layer=layer
end
if not YAPath.segs then YAPath.segs={} end
local need=#pts-1
if need<0 then need=0 end
local made=0
for i=1,need do
local a,b=pts[i],pts[i+1]
local dx,dy=b.x-a.x,b.y-a.y
local len=math.sqrt(dx*dx+dy*dy)
local seg=YAPath.segs[i]
if len>=0.5 then
if not seg then
seg=UIObjPool:GetObject(YA_LINE_URL)
if not seg then break end
pcall(function() seg.touchable=false; layer:AddChild(seg) end)
YAPath.segs[i]=seg
end
pcall(function()
seg.visible=true
seg:SetSize(len, YA_THICK)
seg:SetXY(a.x, a.y)
seg.rotation=yaAngle(dy,dx)
end)
made=i
elseif seg then
pcall(function() seg.visible=false end)
end
end
local total=#YAPath.segs
for i=(made+1),total do
local seg=YAPath.segs[i]
if seg then pcall(function() seg.visible=false end) end
end
DBG("path_drawn segs="..tostring(made))
end
local function yaProgress(hero, pts, cum)
local n=#pts
if n<2 then return 0 end
local lo=YAPath.hideIdx or 1
if lo<1 then lo=1 end
if lo>n-1 then lo=n-1 end
local hi=lo+10
if hi>n-1 then hi=n-1 end
local best=1e18; local prog=cum[lo]
for k=lo,hi do
local a,b=pts[k],pts[k+1]
local abx,aby=b.x-a.x,b.y-a.y
local L2=abx*abx+aby*aby
local t=0
if L2>1e-6 then t=((hero.x-a.x)*abx+(hero.y-a.y)*aby)/L2 end
if t<0 then t=0 elseif t>1 then t=1 end
local px,py=a.x+abx*t,a.y+aby*t
local dx,dy=hero.x-px,hero.y-py
local d2=dx*dx+dy*dy
if d2<best then best=d2; prog=cum[k]+t*math.sqrt(L2) end
end
return prog
end
local function yaEraseTick()
if not YAPath.active or not YAPath.pts then return end
local showOK=false
pcall(function() showOK=(uiMgr:IsShowing(UI_Tag.MiniMapWnd)==true) end)
if not showOK then return end
pcall(function()
local host=GameApp.Instance.GameData.Self.PlayerSelf
if not host or not host.Skin then return end
local mm=yaMiniMap(YAPath.panel); if not mm then return end
local hp=mm:WorldPos2MiniInt100(host.Skin.Position)
local hero={x=hp.x,y=hp.y}
if YAPath.lastHero then
local ddx,ddz=hero.x-YAPath.lastHero.x,hero.y-YAPath.lastHero.y
if (ddx*ddx+ddz*ddz)<4.0 then return end
end
YAPath.lastHero=hero
local prog=yaProgress(hero, YAPath.pts, YAPath.cum)
local total=YAPath.cum[#YAPath.cum]
local idx=YAPath.hideIdx or 1
if idx<1 then idx=1 end
while (idx+1)<=#YAPath.pts and YAPath.cum[idx+1]<=prog+1 do
local seg=YAPath.segs[idx]
if seg then seg.visible=false end
idx=idx+1
end
YAPath.hideIdx=idx
if prog>=total-2 then
yaClearSegs(); YAPath.active=false; YAPath.pts=nil; YAPath.cum=nil; YAPath.world=nil
DBG("path_arrived")
end
end)
end
local function yaResetPath()
 yaClearSegs()
 YAPath.active=false; YAPath.pts=nil; YAPath.cum=nil; YAPath.world=nil
 YAPath.hideIdx=1; YAPath.lastHero=nil
end
local function yaStart(panel, targetWP)
 local host=GameApp.Instance.GameData.Self.PlayerSelf
 if not host or not host.Skin then DBG("path_no_host"); return false end
 local hx,hz=host.Skin.Position.x,host.Skin.Position.z
 if (targetWP.x-hx)*(targetWP.x-hx)+(targetWP.z-hz)*(targetWP.z-hz)<4 then return false end
 -- debounce: ignore repeats within 0.35s or same target within 2s to prevent stutter
 local now=rt()
 if YAPath.lastAt and (now-YAPath.lastAt)<0.35 then return false end
 if YAPath.lastTarget and YAPath.lastAt and (now-YAPath.lastAt)<2.0 then
 local dx,dz=targetWP.x-YAPath.lastTarget.x,targetWP.z-YAPath.lastTarget.z
 if dx*dx+dz*dz<2.25 then return false end
 end
 YAPath.lastAt=now; YAPath.lastTarget={x=targetWP.x,z=targetWP.z}
 local worldPts=nil
 pcall(function()
 local wm=GameApp.Instance.LevelManager.WorldMap.WorldMapManager
 local pf=wm.PathFinding or wm.pathFinding
 local list=pf:FindPathToArea(host.Skin.Position, targetWP, 2.0)
 if list and list.Count and list.Count>0 then
 worldPts={}
 for j=0,list.Count-1 do
 worldPts[#worldPts+1]=list[j]
 if #worldPts>=256 then break end
 end
 end
 end)
 if not worldPts or #worldPts<1 then DBG("path_unreachable_empty"); yaResetPath(); return false end
 local last=worldPts[#worldPts]
 local rx,rz=(last.x-targetWP.x),(last.z-targetWP.z)
 local reach=math.sqrt(rx*rx+rz*rz)
 if reach>YA_REACH_TOL then DBG(string.format("path_unreachable_far %.1f", reach)); yaResetPath(); return false end
 -- ?????????????????????????
 pcall(function()
 local info=CS.HeroPathfindingInfo(); info.ArriveRd=1.5; info.EndPos=targetWP
 host.State:OnHeroPathfinding(info)
 end)
 DBG(string.format("path_move wp=(%.1f,%.1f) reach=%.1f", targetWP.x, targetWP.z, reach))
 if #worldPts<2 then table.insert(worldPts,1,host.Skin.Position) end
 local pts,cum=yaBuildMini(worldPts, panel)
 if not pts then DBG("path_build_fail"); return true end
 yaClearSegs()
 YAPath.active=true; YAPath.panel=panel; YAPath.pts=pts; YAPath.cum=cum; YAPath.world=worldPts
 YAPath.hideIdx=1; YAPath.lastHero=nil
 yaDrawSegs(panel, pts)
 if not YAPath.timer then
 YAPath.timer=true
 pcall(function() CS.XTimerManager.Instance:AddTimer("YAPathErase", yaEraseTick, 0.4, 100000) end)
 end
 DBG(string.format("path_start npts=%d", #pts))
 return true
end
-- Android/mouse detection: pure touch has no right-click, never move on tap
local function yaDeviceInfo()
 local android=false; local mouse=true; local touch=0
 pcall(function() android=(CS.UnityEngine.Application.platform==CS.UnityEngine.RuntimePlatform.Android) end)
 pcall(function() local v=CS.UnityEngine.Input.mousePresent; if v~=nil then mouse=(v==true) end end)
 pcall(function() touch=CS.UnityEngine.Input.touchCount or 0 end)
 return {android=android, mouse=mouse, touch=touch}
end
local function yaInMap(panel, sx, sy)
 local comp=panel.ui_minimap_com
 local layer0=panel.ui_layer0 or (comp and comp:GetChild("layer0"))
 local mm=yaMiniMap(panel)
 if not layer0 or not mm then return false,nil,nil end
 local ok,fx,fy=pcall(ScreenPos2FuiPosNoGC,sx,sy)
 if not ok then return false,nil,nil end
 local ip=CS.UnityEngine.Vector2(fx,fy)
 local map=comp and comp:GetChild("mapload")
 if map then
 local mlp=map:GlobalToLocal(ip)
 local mw=map.width or 0; local mh=map.height or 0
 if mlp.x<0 or mlp.y<0 or mlp.x>mw or mlp.y>mh then return false,ip,layer0 end
 end
 return true,ip,layer0
end
local RC={pressed=false,x=0,y=0,t=0}
local function yaRightClickTick(panel)
 if not panel then return end
 local showing=false
 pcall(function() showing=(uiMgr:IsShowing(UI_Tag.MiniMapWnd)==true) end)
 if not showing then RC.pressed=false; return end
 if tonumber(cfgCached("autopath.ini","enabled",1))==0 then RC.pressed=false; return end
 if YAPath.device and YAPath.device.mouse==false then return end
 local down,up=false,false
 pcall(function()
 down=(CS.UnityEngine.Input.GetMouseButtonDown(1)==true)
 up=(CS.UnityEngine.Input.GetMouseButtonUp(1)==true)
 end)
 if down then
 local mp=CS.UnityEngine.Input.mousePosition
 RC.pressed=yaInMap(panel,mp.x,mp.y); RC.x=mp.x; RC.y=mp.y; RC.t=rt()
 return
 end
 if not up or not RC.pressed then return end
 RC.pressed=false
 if (rt()-RC.t)>2.0 then return end
 local mp=CS.UnityEngine.Input.mousePosition
 if math.abs(mp.x-RC.x)>12 or math.abs(mp.y-RC.y)>12 then return end
 local hit,ip,layer0=yaInMap(panel,mp.x,mp.y)
 if not hit then DBG(string.format("RC_OUT %.0f,%.0f",mp.x,mp.y)); return end
 local mm=yaMiniMap(panel)
 if not mm then return end
 local lp=layer0:GlobalToLocal(ip)
 local wp=mm:Mini2WorldPos(lp)
 if not wp then return end
 local okr=yaStart(panel, wp)
 DBG(string.format("PATHTAP_RC ok=%s wp=(%.1f,%.1f)", tostring(okr), wp.x, wp.z))
end
local function yaInstall(panel)
 if not panel or panel._yaP2 then return end
 if not panel.ui_minimap_com then return end
 panel._yaP2=true
 YAPath.panel=panel
 YAPath.device=yaDeviceInfo()
 P("?????? android="..tostring(YAPath.device.android).." mouse="..tostring(YAPath.device.mouse))
 if not YAPath.rcTimer then
 YAPath.rcTimer=true
 pcall(function() CS.XTimerManager.Instance:AddTimer("YARightClick", function()
 if YAPath.panel then pcall(function() yaRightClickTick(YAPath.panel) end) end
 end, 0.05, 1000000) end)
 end
 if YAPath.active and YAPath.world then
 local pts,cum=yaBuildMini(YAPath.world, panel)
 if pts then YAPath.panel=panel; YAPath.pts=pts; YAPath.cum=cum; YAPath.hideIdx=1; YAPath.lastHero=nil; yaDrawSegs(panel,pts) end
 end
 pcall(function() yaSandboxMapStart() end)
 DBG("path2_installed")
end
local function patchClass(cls, tag)
if not cls or not cls.contentInit or cls._yaCI then return end
cls._yaCI=true
local orig=cls.contentInit
cls.contentInit=function(self,...)
orig(self,...)
pcall(function() tag(self) end)
DBG("ci_hooked")
end
end
local function hookAuto(id, globalName, tag)
local function apply(cls)
pcall(function() patchClass(cls, tag) end)
pcall(function() patchClass(_G[globalName], tag) end)
end
local rf=__DISTILLER.FACTORIES[id]
if rf then
__DISTILLER.FACTORIES[id]=function(require)
local cls=rf(require)
apply(cls)
return cls
end
end
pcall(function() apply(nil) end)
DBG("autohook "..id.." loaded="..tostring(_G[globalName]~=nil))
end
-- ===== Imported Lua modules (App writes yamodules/*.lua + yamodules/enabled.txt) =====
local YAMod={loaded=false}
local function yaModEnabled(id, enabled)
if not enabled then return true end
local id2=string.lower(id)
local pat="(^|,)%s*"..id2:gsub("([^%w])","%%%1").."%s*(,|$)"
return string.find(string.lower(enabled), pat)~=nil
end
local function yaLoadModules()
if YAMod.loaded then return end
YAMod.loaded=true
local d=dp(); if not d then return end
local dir=d.."/yamodules"
local ok,files=pcall(function() return CS.System.IO.Directory.GetFiles(dir,"*.lua") end)
if not ok or not files then DBG("mods_dir_missing"); return end
local enabledTxt=""
pcall(function() enabledTxt=CS.System.IO.File.ReadAllText(dir.."/enabled.txt") end)
local n=0
for i=0,files.Length-1 do
local f=files[i]
pcall(function()
local name=CS.System.IO.Path.GetFileNameWithoutExtension(f)
local id=tostring(name or "")
if id=="" then return end
if not yaModEnabled(id, enabledTxt) then DBG("mod_skip "..id); return end
local code=CS.System.IO.File.ReadAllText(f)
if not code or code=="" then return end
local fn,err=load(code, "="..id, "t", _G)
if not fn then DBG("mod_compile_err "..id.." "..tostring(err)); P("module compile error "..id.." "..tostring(err)); return end
local okr,res=pcall(fn)
if not okr then DBG("mod_run_err "..id.." "..tostring(res)); P("module runtime error "..id.." "..tostring(res)); return end
n=n+1; DBG("mod_ok "..id)
end)
end
P("Lua modules loaded n="..tostring(n))
end

hookAuto("UI/MainWnd/LeftTopMapWnd/LeftTopMapWndAuto","LeftTopMapWnd",function(self)
startChargeLoop()
pcall(yaLoadModules)
pcall(yaSandboxMapStart)
end)
hookAuto("UI/MiniMap/MiniMapWnd/MiniMapWndAuto","MiniMapWnd",function(self)
startChargeLoop()
pcall(yaLoadModules)
pcall(yaSandboxMapStart)
local tries=0
local function bind()
local c=self.ui_MinimapCom
if c and c.ui_minimap_com and c.ui_layer0 and c.MiniMap then
if not c._yaP2 then pcall(function() yaInstall(c) end) end
return
end
tries=tries+1
if tries<=80 then pcall(function() CS.XTimerManager.Instance:AddTimer("YAPathBind", bind, 0.2, 1) end) end
end
bind()
end)
if not YAMap.guard then
YAMap.guard=true
pcall(function() CS.XTimerManager.Instance:AddTimer("YASandboxMapGuard", function() pcall(yaSandboxMapStart) end, 5, 100000) end)
end
P("inject v5 loaded: charge + pathfinding + sandbox map + Lua modules")
end
