
-- ============ INJECTED v2: 进世界后挂钩（工厂包装） ============
do
  local function dp() local ok,v=pcall(function() return CS.UnityEngine.Application.persistentDataPath end); return ok and v end
  local function logOn()
    local d=dp(); if not d then return true end
    local txt; pcall(function() txt=CS.System.IO.File.ReadAllText(d.."/logcfg.ini") end)
    if txt and txt:find("log%s*=%s*0") then return false end
    return true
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
        local th=tonumber(cfg("yacharge.ini","threshold",50)) or 50
        local cnt=tonumber(cfg("yacharge.ini","count",1)) or 1
        if tonumber(cfg("yacharge.ini","enabled",1))==0 then return end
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
-- 整张地图导出：把 MinimapTex 编码 PNG 写 files/ya_map.png（多方案 + 诊断）
local function yaExportMap(panel)
 local lines={}
 local function L(s) lines[#lines+1]=s; pcall(function() P("mapexport "..s) end) end
 L("ver=7")
 local ok=false
 pcall(function()
 local mm=yaMiniMap(panel); if not mm then L("no_mm"); return end
 local tex=mm.MinimapTex; if not tex then L("no_tex"); return end
 L("tex="..tostring(type(tex)))
 pcall(function() L("tex_cs="..tostring(tex:GetType().Name)) end)
 local native=tex
 pcall(function() if tex.nativeTexture then native=tex.nativeTexture end end)
 pcall(function() L("native_cs="..tostring(native:GetType().Name)) end)
 local w,h=nil,nil
 pcall(function() w=native.width; h=native.height end)
 L("size="..tostring(w).."x"..tostring(h))
 local p=dp().."/ya_map.png"
 -- 编码辅助：优先 ImageConversion 静态方法（xLua 未绑定 Texture2D:EncodeToPNG 实例方法）
 local function encodePNG(t2)
 local bytes=nil
 pcall(function() bytes=CS.UnityEngine.ImageConversion.EncodeToPNG(t2) end)
 if not bytes then pcall(function() bytes=t2:EncodeToPNG() end) end
 return bytes
 end
 pcall(function() L("ic="..tostring(CS.UnityEngine.ImageConversion~=nil)..",m="..tostring(CS.UnityEngine.ImageConversion and CS.UnityEngine.ImageConversion.EncodeToPNG~=nil)) end)
 local W,H=w,h
 if not W or W<=0 or not H or H<=0 then W,H=2048,2048 end
 -- 方案1：源是 Texture2D 时直接编码
 local ok1,e1=pcall(function()
 local bytes=encodePNG(native)
 if bytes and bytes.Length and bytes.Length>0 then CS.System.IO.File.WriteAllBytes(p,bytes); ok=true end
 end)
 if not ok then L("encode="..tostring(e1)) end
 -- 方案2：源是 RenderTexture → ReadPixels 到 Texture2D → 编码
 if not ok then
 local okr,er=pcall(function()
 local prev=CS.UnityEngine.RenderTexture.active
 CS.UnityEngine.RenderTexture.active=native
 local t2=CS.UnityEngine.Texture2D(W,H,CS.UnityEngine.TextureFormat.RGBA32,false)
 t2:ReadPixels(CS.UnityEngine.Rect(0,0,W,H),0,0); t2:Apply()
 CS.UnityEngine.RenderTexture.active=prev
 local bytes=encodePNG(t2)
 if bytes and bytes.Length and bytes.Length>0 then CS.System.IO.File.WriteAllBytes(p,bytes); ok=true end
 end)
 if not ok then L("rt_read="..tostring(er)) end
 end
 -- 方案3：Blit 到临时 RT 再读（兜底）
 if not ok then
 local okb,eb=pcall(function()
 local rt=CS.UnityEngine.RenderTexture.GetTemporary(W,H,0,CS.UnityEngine.RenderTextureFormat.ARGB32)
 CS.UnityEngine.Graphics.Blit(native,rt)
 local prev=CS.UnityEngine.RenderTexture.active
 CS.UnityEngine.RenderTexture.active=rt
 local t2=CS.UnityEngine.Texture2D(W,H,CS.UnityEngine.TextureFormat.RGBA32,false)
 t2:ReadPixels(CS.UnityEngine.Rect(0,0,W,H),0,0); t2:Apply()
 CS.UnityEngine.RenderTexture.active=prev
 CS.UnityEngine.RenderTexture.ReleaseTemporary(rt)
 local bytes=encodePNG(t2)
 if bytes and bytes.Length and bytes.Length>0 then CS.System.IO.File.WriteAllBytes(p,bytes); ok=true end
 end)
 if not ok then L("blit="..tostring(eb)) end
 end
 -- 方案4：原始像素兜底（GetPixels32 → 写 RGB 原始字节，App 端解码）
 if not ok then
 local oks,es=pcall(function()
 local S=1024
 local rt=CS.UnityEngine.RenderTexture.GetTemporary(S,S,0,CS.UnityEngine.RenderTextureFormat.ARGB32)
 CS.UnityEngine.Graphics.Blit(native,rt)
 local prev=CS.UnityEngine.RenderTexture.active
 CS.UnityEngine.RenderTexture.active=rt
 local t2=CS.UnityEngine.Texture2D(S,S,CS.UnityEngine.TextureFormat.RGBA32,false)
 t2:ReadPixels(CS.UnityEngine.Rect(0,0,S,S),0,0); t2:Apply()
 CS.UnityEngine.RenderTexture.active=prev
 CS.UnityEngine.RenderTexture.ReleaseTemporary(rt)
 local px=t2:GetPixels32()
 local rows={}
 for yy=0,S-1 do
 local rb={}
 local base=yy*S
 for xx=0,S-1 do
 local cc=px[base+xx]
 rb[xx+1]=string.char(cc.r,cc.g,cc.b)
 end
 rows[yy+1]=table.concat(rb)
 end
 local raw=table.concat(rows)
 local enc=CS.System.Text.Encoding.GetEncoding(28591)
 CS.System.IO.File.WriteAllBytes(dp().."/ya_map.raw", enc:GetBytes(raw))
 CS.System.IO.File.WriteAllText(dp().."/ya_map.raw.meta", "RAW "..S.." "..S.."\n")
 ok=true
 end)
 if not ok then L("raw="..tostring(es)) end
 end
 pcall(function() local fi=CS.System.IO.FileInfo(p); if fi.Exists then L("wrote="..tostring(fi.Length)) end end)
 end)
 L("done ok="..tostring(ok))
 pcall(function() CS.System.IO.File.WriteAllText(dp().."/ya_mapexport.txt", table.concat(lines,"\n").."\n") end)
 DBG("mapexport ok="..tostring(ok))
end
-- 海洋廉价判定已移除：交由 FindPathToArea 可达性判定，避免把陆地误判为不可走
local YAMarks = {panel=nil, markers={}, timer=false, prefabs=nil}
local YA_MARK_DEFAULT = {
"pigking",
"lightninggoat","lightning_goat","lightgoat","lightninggoat_sp","lightninggoat_sp_sandbox",
"atrium_gate","atrium_statue","pillar_atrium","atrium",
"ruins_entrance","ruins_statue","ancient_altar","ancient_statue","ancient_gateway",
"stalker","stalker_minion",
"tentacle_pillar","tentacle_arm_build","tentacle",
"cave_hole","cave_entrance","sinkhole","antlion_sinkhole","wormhole","nightmarefissure"
}
local YA_MARK_LEN = 14
local YA_MARK_THICK = 5
local function yaPlaceSeg(seg, ax, ay, bx, by, thick)
local dx,dy=bx-ax,by-ay
local len=math.sqrt(dx*dx+dy*dy)
if len<0.5 then pcall(function() seg.visible=false end); return end
pcall(function()
seg.visible=true
seg:SetSize(len, thick)
seg:SetXY(ax, ay)
seg.rotation=yaAngle(dy,dx)
end)
end
local function yaAddSeg(layer, ax, ay, bx, by, thick)
local seg=UIObjPool:GetObject(YA_LINE_URL)
if not seg then return nil end
pcall(function() seg.touchable=false; layer:AddChild(seg) end)
yaPlaceSeg(seg, ax, ay, bx, by, thick)
return seg
end
local function yaMarkPrefabs()
local list={}
local got=false
pcall(function()
local d=dp(); if not d then return end
local txt
pcall(function() txt=CS.System.IO.File.ReadAllText(d.."/yafind.ini") end)
if not txt then pcall(function() txt=CS.System.IO.File.ReadAllText(d.."/yamarks.ini") end) end
if txt then
for line in string.gmatch(txt,"[^\r\n]+") do
line=string.match(line,"^%s*(.-)%s*$") or ""
if line~="" and string.sub(line,1,1)~="#" then
local id=string.match(line,"^([^=]+)") or line
id=string.match(id,"^%s*(.-)%s*$") or id
if id~="" then list[#list+1]=id end
end
end
got=true
end
end)
if got and #list>0 then return list end
return YA_MARK_DEFAULT
end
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
local function yaCfgFlag(key, def)
 local v=def
 pcall(function()
 local d=dp(); if not d then return end
 local txt
 pcall(function() txt=CS.System.IO.File.ReadAllText(d.."/yabiome.ini") end)
 if txt then
 local p=string.match(txt,key.."%s*=%s*(%d+)")
 if p~=nil then v=(tonumber(p)~=0) end
 else v=true end
 end)
 return v
end
local function yaBiomeOn()
 if not yaInSandbox() then return false end
 return yaCfgFlag("enabled", true)
end
local function yaPoiOn()
 return yaCfgFlag("poi", true)
end
local function yaMarksRefresh(panel)
 if not panel or not panel.ui_layer0 then return end
 if not yaBiomeOn() then return end
 DBG("biome_refresh")
 if YAMarks.panel~=panel then
 YAMarks.panel=panel; YAMarks.markers={}; YAMarks.prefabs=yaMarkPrefabs()
 end
 if not YAMarks.seenw then YAMarks.seenw={} end
 local layer=panel.ui_layer0
 local mm=yaMiniMap(panel); if not mm then return end
 local prefabs=YAMarks.prefabs or YA_MARK_DEFAULT
 local drawPoi=yaPoiOn()
 local wt="?"; local px,pz=0,0
 pcall(function()
 local wtv=GameApp.Instance.GameData.CurLevelData.CurPlayModel
 if wtv~=nil then wt=tostring(wtv) end
 local host=GameApp.Instance.GameData.Self.PlayerSelf
 if host and host.Skin and host.Skin.Position then px,pz=host.Skin.Position.x,host.Skin.Position.z end
 end)
 for _,prefab in ipairs(prefabs) do
 pcall(function()
 local list=GameApp.Instance.UnitManager:GetUnitsByObjName(prefab)
 if list then
 local n=list.Count or #list
 for i=0,n-1 do
 local u=list[i] or list[i+1]
 if u and u.Skin and u.Skin.Position then
 local oid=u.ObjId or u.Objid or i
 local key=tostring(prefab).."#"..tostring(oid)
 local mp=mm:WorldPos2MiniInt100(u.Skin.Position)
 local wp=u.Skin.Position
 YAMarks.seenw[key]={prefab=prefab,x=wp.x,z=wp.z}
 if drawPoi then
 local m=YAMarks.markers[key]
 if not m then
 local h=yaAddSeg(layer, mp.x-YA_MARK_LEN, mp.y, mp.x+YA_MARK_LEN, mp.y, YA_MARK_THICK)
 local v=yaAddSeg(layer, mp.x, mp.y-YA_MARK_LEN, mp.x, mp.y+YA_MARK_LEN, YA_MARK_THICK)
 YAMarks.markers[key]={h=h,v=v}
 DBG("mark "..tostring(prefab).." ("..string.format("%.1f,%.1f",mp.x,mp.y)..")")
 else
 if m.h then yaPlaceSeg(m.h, mp.x-YA_MARK_LEN, mp.y, mp.x+YA_MARK_LEN, mp.y, YA_MARK_THICK) end
 if m.v then yaPlaceSeg(m.v, mp.x, mp.y-YA_MARK_LEN, mp.x, mp.y+YA_MARK_LEN, YA_MARK_THICK) end
 end
 end
 end
 end
 end
 end)
 end
 pcall(function()
 local buf={string.format("W|%s|%.1f|%.1f", wt, px, pz)}
 local hit=0
 for _,e in pairs(YAMarks.seenw) do
 buf[#buf+1]=string.format("P|%s|%.1f|%.1f", tostring(e.prefab), e.x, e.z)
 hit=hit+1
 end
 local d=dp(); if not d then return end
 CS.System.IO.File.WriteAllText(d.."/ya_mapdata.txt", table.concat(buf,"\n").."\n")
 DBG("mapdata_wrote n="..tostring(hit))
 end)
end
local function yaScanLog()
if not yaBiomeOn() then DBG("biome_off"); return end
pcall(function()
local wt=GameApp.Instance.GameData.CurLevelData.CurPlayModel
DBG("world_type="..tostring(wt))
end)
local prefabs=yaMarkPrefabs()
for _,prefab in ipairs(prefabs) do
pcall(function()
local list=GameApp.Instance.UnitManager:GetUnitsByObjName(prefab)
if list then
local n=list.Count or #list
if n>0 then
DBG("find "..prefab.." n="..tostring(n))
local shown=0
for i=0,n-1 do
local u=list[i] or list[i+1]
if u and u.Skin and u.Skin.Position then
local p=u.Skin.Position
DBG(string.format("  %s@(%.1f,%.1f)", prefab, p.x, p.z))
shown=shown+1
if shown>=6 then break end
end
end
end
end
end)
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
local function yaStart(panel, targetWP)
local host=GameApp.Instance.GameData.Self.PlayerSelf
if not host or not host.Skin then DBG("path_no_host"); return false end
local worldPts=nil
pcall(function()
local wm=GameApp.Instance.LevelManager.WorldMap.WorldMapManager
local pf=wm.PathFinding or wm.pathFinding
local list=pf:FindPathToArea(host.Skin.Position, targetWP, 2.0)
if list and list.Count and list.Count>0 then
worldPts={}
for j=0,list.Count-1 do worldPts[#worldPts+1]=list[j] end
end
end)
if not worldPts or #worldPts<1 then DBG("path_unreachable_empty"); return false end
local last=worldPts[#worldPts]
local rx,rz=(last.x-targetWP.x),(last.z-targetWP.z)
local reach=math.sqrt(rx*rx+rz*rz)
if reach>YA_REACH_TOL then DBG(string.format("path_unreachable_far %.1f", reach)); return false end
-- 先触发移动，保证可达即会走（绘制失败也不影响移动）
pcall(function()
local info=CS.HeroPathfindingInfo(); info.ArriveRd=1.5; info.EndPos=targetWP
host.State:OnHeroPathfinding(info)
end)
DBG(string.format("path_move wp=(%.1f,%.1f) reach=%.1f", targetWP.x, targetWP.z, reach))
if #worldPts<2 then table.insert(worldPts,1,host.Skin.Position) end
local pts,cum=yaBuildMini(worldPts, panel)
if not pts then DBG("path_build_fail"); return true end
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
local function yaRightClickTick(panel)
 if not panel then return end
 local down=false
 pcall(function() down=CS.UnityEngine.Input.GetMouseButton(1) end)
 local prev=YAPath.rcPrev or false
 YAPath.rcPrev=down
 if not down or prev then return end
 local showing=false
 pcall(function() showing=(uiMgr:IsShowing(UI_Tag.MiniMapWnd)==true) end)
 if not showing then return end
 if tonumber(cfg("autopath.ini","enabled",1))==0 then return end
 pcall(function()
 local comp=panel.ui_minimap_com
 local layer0=panel.ui_layer0 or (comp and comp:GetChild("layer0"))
 local mm=yaMiniMap(panel)
 if not layer0 or not mm then return end
 local mp=CS.UnityEngine.Input.mousePosition
 local fx,fy=ScreenPos2FuiPosNoGC(mp.x,mp.y)
 local ip=CS.UnityEngine.Vector2(fx,fy)
 local map=comp and comp:GetChild("mapload")
 if map then
 local mlp=map:GlobalToLocal(ip)
 if mlp.x<0 or mlp.y<0 or mlp.x>map.width or mlp.y>map.height then DBG(string.format("RC_OUT %.0f,%.0f",mlp.x,mlp.y)); return end
 end
 local lp=layer0:GlobalToLocal(ip)
 local wp=mm:Mini2WorldPos(lp)
 if not wp then return end
 local okr=yaStart(panel, wp)
 DBG(string.format("PATHTAP_RC ok=%s wp=(%.1f,%.1f)", tostring(okr), wp.x, wp.z))
 end)
end
local function yaInstall(panel)
if not panel or panel._yaP2 then return end
if not panel.ui_minimap_com then return end
panel._yaP2=true
YAPath.panel=panel
local comp=panel.ui_minimap_com
if not YAPath.rcTimer then
YAPath.rcTimer=true
pcall(function() CS.XTimerManager.Instance:AddTimer("YARightClick", function()
if YAPath.panel then pcall(function() yaRightClickTick(YAPath.panel) end) end
end, 0.03, 1000000) end)
end
if YAPath.active and YAPath.world then
local pts,cum=yaBuildMini(YAPath.world, panel)
if pts then YAPath.panel=panel; YAPath.pts=pts; YAPath.cum=cum; YAPath.hideIdx=1; YAPath.lastHero=nil; yaDrawSegs(panel,pts) end
end
 pcall(function() yaMarksRefresh(panel) end)
 pcall(function() yaExportMap(panel) end)
 if not YAMarks.timer then
 YAMarks.timer=true
 pcall(function() CS.XTimerManager.Instance:AddTimer("YAMarksRefresh", function()
 local showOK=false
 pcall(function() showOK=(uiMgr:IsShowing(UI_Tag.MiniMapWnd)==true) end)
 if showOK and YAPath.panel then pcall(function() yaMarksRefresh(YAPath.panel) end) end
 YAMarks.ecount=(YAMarks.ecount or 0)+1
 if showOK and YAPath.panel and (YAMarks.ecount%3==0) then pcall(function() yaExportMap(YAPath.panel) end) end
 end, 3, 100000) end)
 end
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
hookAuto("UI/MainWnd/LeftTopMapWnd/LeftTopMapWndAuto","LeftTopMapWnd",function(self)
startChargeLoop()
end)
hookAuto("UI/MiniMap/MiniMapWnd/MiniMapWndAuto","MiniMapWnd",function(self)
startChargeLoop()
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
P("注入v4已装载(寻路优化版)")
end
