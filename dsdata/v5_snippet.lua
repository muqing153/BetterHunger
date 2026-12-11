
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

  -- ===== 自动添加：识别所有可充能装备，仅对装备栏中的装备添加对应燃料 =====
  local yaReadPixels32 -- forward decl, real implementation is below (map exporter)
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

  local autoAddStarted=false
    local function startAutoAddLoop()
      if autoAddStarted then return end
      autoAddStarted=true
      DBG("autoadd_started")
      -- COOLDOWN:发送防抖(秒)；VERIFY:耐久同步观测窗口(秒)；MAXFAIL:连续无进展暂停阈值
      local COOLDOWN=1.0; local VERIFY=8.0; local MAXFAIL=3
      local lastEnabled=1
      local noFuelLogged={}
      local noDefLogged={}
      local defLogged={}
      local cfgAllCache={t=-1e9,v={}}
      local targetDefsCache=nil
      local chargeMapCache=nil
      -- 逐件状态：以 ItemObjId 为键，覆盖装备栏中所有已装备的可充能物品（武器/护甲/护符等）
      local ItemState={}
      local lastEquipSig=nil
      local globalItemModel=nil

      local BONE_ALIASES={"armor_bone","armorskeleton","armor_skeleton","bonearmor","armorbone","bone_armor","armour_bone","bonearmour","armourbone","bone_armour"}

      local function normPrefab(p) return tostring(p or ""):lower():gsub("[_%-]","") end

      local FUEL_ACTION={}
      pcall(function()
        FUEL_ACTION.nightmarefuel=Starve.Com_Actions.Addnightmarefuel
        FUEL_ACTION.burnablefuel=Starve.Com_Actions.Addburnablefuel
        FUEL_ACTION.onemanband=Starve.Com_Actions.Addonemanbandfuel
        FUEL_ACTION.chemicalfuel=Starve.Com_Actions.Addchemicalfuel
        FUEL_ACTION.wormlightfuel=Starve.Com_Actions.Addwormlightfuel
        FUEL_ACTION.rocstatuefuel=Starve.Com_Actions.Addrocstatuefuel
        FUEL_ACTION.thunderfuel=Starve.Com_Actions.Addthunderfuel
        FUEL_ACTION.cavefuel=Starve.Com_Actions.Addcavefuel
        FUEL_ACTION.bloodfuel=Starve.Com_Actions.Addbloodfuel
        FUEL_ACTION.moonfuel=Starve.Com_Actions.AddMoonFuel
        FUEL_ACTION.petalsfuel=Starve.Com_Actions.Addpetalsfuel
        FUEL_ACTION.usagefuel=Starve.Com_Actions.Addusagefuel
        FUEL_ACTION.magicfuel=Starve.Com_Actions.Addmagicfuel
      end)

      local function nowT() local ok,v=pcall(function() return CS.UnityEngine.Time.time end); return ok and v or 0 end
      local function bd() return GameApp.Instance and GameApp.Instance.GameData and GameApp.Instance.GameData.Self and GameApp.Instance.GameData.Self.BagData end
      local function readAddCfgAll()
        local t=rt()
        if cfgAllCache.v and (t-cfgAllCache.t)<5.0 then return cfgAllCache.v end
        local d=dp(); local v={}
        local function merge(path)
          local txt
          if d then pcall(function() txt=CS.System.IO.File.ReadAllText(d.."/"..path) end) end
          if txt then
            for k,val in txt:gmatch("([%w_]+)%s*=%s*([^\r\n]+)") do
              if v[k]==nil then v[k]=val end
            end
          end
        end
        merge("yaadd.ini"); merge("yacharge.ini")
        cfgAllCache={t=t,v=v}
        return v
      end
      local function addCfg(key,def)
        local v=readAddCfgAll()[key]
        if v==nil then return def end
        return v
      end
      local function useLeftOf(it)
        if not it then return nil end
        local ok,v=pcall(function() return tonumber(it.UseLeft) end)
        if ok then return v end
        return nil
      end
      -- 已移除整栏遍历：改为按槽位读取武器/身体护甲
      local function chargeMap()
        if chargeMapCache~=nil then return chargeMapCache end
        local map={}
        pcall(function()
          local tb=GetTableConfig(GameConfig.charge_sort)
          for _,data in pairs(tb or {}) do
            local fuelStr=string.gsub(tostring(data.Fuel or ""),"(\".-\"),%d+;","%1,")
            local fuels=ChangeStringToTable(fuelStr)
            local targets=ChangeStringToTable(tostring(data.Target or ""))
            for _,f in pairs(fuels or {}) do
              if type(f)=="string" and f~="" then
                local set=map[f]
                if not set then set={}; map[f]=set end
                for _,t in pairs(targets or {}) do
                  if type(t)=="string" and t~="" then set[t]=true end
                end
              end
            end
          end
        end)
        if next(map)~=nil then chargeMapCache=map end
        return map
      end
      local function getTargetDefs()
        if targetDefsCache~=nil then return targetDefsCache end
        local defs={}
        local chargeAct
        pcall(function() chargeAct=Starve.Com_Actions.Charge end)
        local map=chargeMap()
        local any=false
        for fuel,set in pairs(map) do
          local act=FUEL_ACTION[fuel] or chargeAct
          if act~=nil then
            for target in pairs(set) do
              local d=defs[target]
              if d==nil then d={fuels={}}; defs[target]=d end
              d.fuels[fuel]=act
              any=true
            end
          end
        end
        -- 骨头盔甲/骨类别名：噩梦燃料
        for _,p in ipairs(BONE_ALIASES) do
          local d=defs[p]
          if d==nil then d={fuels={}}; defs[p]=d end
          d.fuels["nightmarefuel"]=Starve.Com_Actions.Addnightmarefuel
          any=true
        end
        -- 魔光护符：噩梦燃料
        local d=defs.yellowamulet
        if d==nil then d={fuels={}}; defs.yellowamulet=d end
        d.fuels["nightmarefuel"]=Starve.Com_Actions.Addnightmarefuel
        any=true
        if any then targetDefsCache=defs end
        return defs
      end
      local function findDef(defs,prefab)
        local d=defs[prefab]
        if d~=nil then return d end
        local n=normPrefab(prefab)
        for k,v in pairs(defs) do
          if normPrefab(k)==n then return v end
        end
        return nil
      end
      -- ===== 装备栏读取：遍历 Equipbag.ItemLst（与游戏 CheckBag/EquipSlot 逻辑一致）=====
      local function globalConfig(prefab)
        if not globalItemModel or not prefab or prefab=="" then return nil end
        local ok,cfg=pcall(function() return globalItemModel.GetConfigByPrefab(prefab) end)
        if ok then return cfg end
        return nil
      end
      -- 列出装备栏内的所有物品（0 基 ItemLst；每项含 EquipSlot/ItemType）
      local function listEquipItems()
        local b=bd(); if not b then return nil end
        local eq=b:GetInventory(Bag_Type.Equipbag); if not eq then return nil end
        local out={}
        local lst=eq.ItemLst
        if lst then
          local n=tonumber(lst.Count) or 0
          for i=0,n-1 do
            local it=lst[i]
            if it and it.Prefab then out[#out+1]=it end
          end
        end
        -- 回退：ItemLst 为空时按 FindItemByIndex（入参为 EquipSlot=1..3）读取
        if #out==0 then
          for i=1,3 do
            local it=nil
            pcall(function() it=eq:FindItemByIndex(i) end)
            if it and it.Prefab then out[#out+1]=it end
          end
        end
        return out
      end
      local function equipSignature(items)
        local ids={}
        if items then for _,it in ipairs(items) do ids[#ids+1]=tostring(it.ItemObjId or 0) end end
        return table.concat(ids,",")
      end
      local function writeEquipProbe(items)
        local lines={"YA_SLOTPROBE 2","equip_count="..tostring(items and #items or 0)}
        if items then
          for _,it in ipairs(items) do
            local cfg=globalConfig(it.Prefab)
            lines[#lines+1]=string.format("prefab=%s type=%s sub=%s equipSlot=%s useLeft=%s objId=%s",
              tostring(it.Prefab),tostring(cfg and cfg.ItemType),tostring(cfg and cfg.ItemSubType),
              tostring(it.EquipSlot),tostring(it.UseLeft),tostring(it.ItemObjId))
          end
        end
        pcall(function() CS.System.IO.File.WriteAllText(dp().."/ya_slotprobe.txt", table.concat(lines,"\n").."\n") end)
      end
      local function collectFromBag(b,bagType,fuelPrefab,out)
        local inv=nil
        pcall(function() inv=b:GetInventory(bagType) end)
        if inv and inv.ItemLst then
          for i=0,inv.ItemLst.Count-1 do
            local it=inv.ItemLst[i]
            if it and it.Prefab==fuelPrefab and (it.Count==nil or (tonumber(it.Count) or 1)>0) then out[#out+1]=it end
          end
        end
      end
      -- 燃料可能放在主背包/额外包/宠物包等任意携带背包，优先用全量 GetItemList（与游戏充能面板一致）
      local function findFuelItems(b,fuelPrefab)
        local out={}
        local lst=nil
        pcall(function() lst=b:GetItemList() end)
        if lst and lst.Count then
          for i=0,lst.Count-1 do
            local it=lst[i]
            if it and it.Prefab==fuelPrefab and (it.Count==nil or (tonumber(it.Count) or 1)>0) then out[#out+1]=it end
          end
        end
        if #out==0 then
          collectFromBag(b,Bag_Type.Inventorybag,fuelPrefab,out)
          pcall(function() collectFromBag(b,Bag_Type.Extrabag,fuelPrefab,out) end)
          pcall(function() collectFromBag(b,Bag_Type.PetBag,fuelPrefab,out) end)
        end
        return out
      end
      -- 发送门控：仅在真正的游戏世界（沙盒/个人世界）内、且未打开聊天/求助频道时发送。
      -- 频道/组队/主城/加入别人世界等联机界面一律不发，避免持续发包干扰“加入”按钮与加入请求。
      local function canAutoAddNow()
        if not yaInSandbox() then return false end
        local ok,showing=pcall(function() return uiMgr:IsShowing(UI_Tag.ChatWnd) end)
        if ok and showing==true then return false end
        return true
      end
      local function sendDirect(target,fuelObjId,action)
        if action==192 then
          -- DoCanBeBagAction(itemId, beItemId, action)：itemId=燃料(被使用)，beItemId=装备(作用目标)
          local ok=pcall(function()
            GameApp.Instance.UnitManager.Self:DoCanBeBagAction(fuelObjId,target.ItemObjId,192)
          end)
          if ok then return true end
        end
        return pcall(function()
          local r=Starve.Client_Play_Action_Req()
          r.TargetObjId=target.ItemObjId
          r.CondItemObjId=fuelObjId
          r.ActionType=action
          SendNetMsg(ClientMessageID.ClientPlayActionReq,r)
        end)
      end
      -- 持续补加：耐久有上升即视为“有进展”，本轮继续交给 processItem 判断是否仍低于阈值；
      -- 仅在耐久同步观测窗口内跳过，避免重复发送；连续多次无进展才暂停该物品，避免无效燃料死循环。
      local function verifyItem(st,t,it)
        if not st.pending then return false end
        local ul=useLeftOf(it) or 0
        if ul>st.pending.before then
          P(string.format("填充进展: %s 耐久 %d%% -> %d%%",tostring(it.Prefab),st.pending.before,ul))
          st.pending=nil; st.fails=0; st.noProgress=0
          return false
        elseif (t-st.pending.time)<VERIFY then
          return true
        else
          st.noProgress=(st.noProgress or 0)+1; st.pending=nil
          P("填充无进展，累计=",st.noProgress)
          if st.noProgress>=MAXFAIL then
            st.disabled=true; P("连续无进展达上限，已暂停该物品: "..tostring(it.Prefab)); return true
          end
          return false
        end
      end
      local function processItem(it,t)
        local objId=tonumber(it.ItemObjId) or 0
        local prefab=tostring(it.Prefab or "")
        local st=ItemState[objId]
        if not st then
          st={key=objId,prefab=prefab,pending=nil,fails=0,noProgress=0,disabled=false,lastSend=0}
          ItemState[objId]=st
        end
        st.prefab=prefab
        if st.disabled then return end
        local def=findDef(getTargetDefs(),prefab)
        local fuels=nil
        if def then
          fuels=def.fuels
          if not fuels then
            fuels={}
            if def.fuel then fuels[def.fuel]=def.action end
          end
        end
        if not def then
          if not noDefLogged[prefab] then noDefLogged[prefab]=true; DBG("equip_nodef="..prefab) end
          return
        end
        if not defLogged[prefab] then
          defLogged[prefab]=true
          local cl={}
          for f,a in pairs(fuels or {}) do cl[#cl+1]=tostring(f).."="..tostring(a) end
          DBG("equip_def="..prefab.." fuels="..table.concat(cl,","))
        end
        local b=bd(); if not b then return end
        local cur=it
        pcall(function() local c=b:GetInventoryItem(objId); if c then cur=c end end)
        if st.pending and verifyItem(st,t,cur) then return end
        local ul=useLeftOf(cur)
        if ul==nil then return end
        local th=tonumber(addCfg("threshold",50)) or 50
        if th<1 then th=1 elseif th>100 then th=100 end
        if ul>=th then return end
        local chosenFuel=nil; local chosenAct=nil; local fs={}
        for f,a in pairs(fuels) do
          local got=findFuelItems(b,f)
          if #got>0 then chosenFuel=f; chosenAct=a; fs=got; break end
        end
        if #fs==0 then
          if not noFuelLogged[prefab] then
            noFuelLogged[prefab]=true
            P("自动填充: 装备 ",prefab," 未找到燃料 ",tostring(def.fuel))
          end
          return
        end
        if (t-st.lastSend)<COOLDOWN then return end
        local cnt=tonumber(addCfg("count",1)) or 1
        if cnt<1 then cnt=1 elseif cnt>20 then cnt=20 end
        local avail=0
        for _,x in ipairs(fs) do avail=avail+(tonumber(x.Count) or 1) end
        local toAdd=math.min(cnt,avail)
        if toAdd<=0 then return end
        local sent=0
        for _,x in ipairs(fs) do
          local q=tonumber(x.Count) or 1
          for _=1,q do
            if sent>=toAdd then break end
            sendDirect(cur,x.ItemObjId,chosenAct)
            sent=sent+1
          end
          if sent>=toAdd then break end
        end
        st.lastSend=t
        st.pending={time=t,before=ul}
        P(string.format("自动填充[%s]: %s 耐久 %d%% < %d%%，燃料 %s x%d，动作 %d",
          tostring(objId),prefab,ul,th,tostring(chosenFuel),sent,chosenAct))
      end
      local function processAll()
        pcall(function()
          local enabled=tonumber(addCfg("enabled",1)) or 0
          if enabled~=lastEnabled then
            lastEnabled=enabled
            if enabled==1 then
              for _,st in pairs(ItemState) do st.disabled=false; st.fails=0; st.noProgress=0; st.pending=nil end
            end
          end
          if enabled==0 then return end
          if not canAutoAddNow() then return end
          local items=listEquipItems(); if not items then return end
          local sig=equipSignature(items)
          if lastEquipSig==nil or sig~=lastEquipSig then
            lastEquipSig=sig
            writeEquipProbe(items)
            DBG("equip_sig="..sig)
          end
          local t=nowT()
          for _,it in ipairs(items) do processItem(it,t) end
        end)
      end
      -- 事件合并：装备变更只做一次短延迟处理，避免同一帧重复扫描
      local processScheduled=false
      local function scheduleProcess()
        if processScheduled then return end
        processScheduled=true
        local ok=pcall(function()
          CS.XTimerManager.Instance:AddTimer("YAAutoAddTick", function()
            processScheduled=false
            processAll()
          end, 0.15, 1)
        end)
        if not ok then processScheduled=false; processAll() end
      end
      local function markDirty() scheduleProcess() end
      pcall(function()
        AddOneNetEvent(ServerMessageID.ServerAllBagNtf, function(event)
          local d=event and event.Data
          if d==nil or d.Type==Bag_Type.Equipbag then markDirty() end
        end)
        AddOneNetEvent(ServerMessageID.ServerUnequipNtf, function(event) markDirty() end)
        -- 装备属性变化（耐久/强化）不作为“更换”触发，避免高频唤醒；耐久阈值由兜底轮询处理
        AddOneEvent(GameMessage.UpdateBagIncrementData, function(event) markDirty() end)
        AddOneEvent(UI_Cmd.OnSwapItems, function(event) markDirty() end)
        DBG("autoadd_events_bound")
      end)
      local scanInterval=tonumber(addCfg("scan_interval",5)) or 5
      if scanInterval<3 then scanInterval=3 elseif scanInterval>10 then scanInterval=10 end
      pcall(function() CS.XTimerManager.Instance:AddTimer("YAAutoAddPoll", function() processAll() end,scanInterval,100000) end)
      processAll()
      local initialEnabled=tonumber(addCfg("enabled",1)) or 0
      if initialEnabled==0 then
        P("自动填充未启用（enabled=0），注入已加载但不执行")
      else
        P("自动填充已启动（装备栏全部可充能物品：武器/护甲/护符；事件+兜底轮询）")
      end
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
pcall(function() seg.visible=false; seg:RemoveFromParent() end)
pcall(function() if seg.Dispose then seg:Dispose() end end)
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
  mode="none", strategy="none", done=false, timer=false, scheduled=false,
  nextRow=1, rows={}, types={}, typeMap={}, ntype=0,
  getterObj=nil, getterName=nil, getterArg=1, batch=4, interval=0.8
}
local YA_MAP_FILE = "ya_tiles.txt"
local YA_MAP_PROBE = "ya_mapprobe.txt"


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

local function yaScheduleSandboxMap()
  if YAMap.started or YAMap.scheduled then return end
  YAMap.scheduled=true
  pcall(function()
    CS.XTimerManager.Instance:AddTimer("YASandboxMapStart", function()
      YAMap.scheduled=false
      local showing=false
      pcall(function() showing=(uiMgr:IsShowing(UI_Tag.MiniMapWnd)==true) end)
      if not showing then pcall(yaSandboxMapStart) end
    end, 3.0, 1)
  end)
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
-- 用 FairyGUI.GGraph 纯矢量画线（不依赖任何 UI 包资源；商店包可能未加载导致取不到线贴图）
local function yaGraphColor(r,g,b,a)
 local c=nil
 pcall(function() c=CS.UnityEngine.Color(r,g,b,a) end)
 if not c then pcall(function() c=UnityEngine.Color(r,g,b,a) end) end
 return c
end
local function yaNewGraph(w,h,col)
 local g=nil
 pcall(function() g=FairyGUI.GGraph() end)
 if not g then pcall(function() g=CS.FairyGUI.GGraph() end) end
 if not g then return nil end
 if not col then col=yaGraphColor(0.35,0.75,1.0,0.95) end
 local ok=pcall(function()
  g:SetSize(w,h)
  g:DrawRect(w,h,0,col,col)
  g.touchable=false
 end)
 if not ok then pcall(function() if g.Dispose then g:Dispose() end end); return nil end
 return g
end
local function yaLineColor() return yaGraphColor(0.35,0.75,1.0,0.95) end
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
local col=yaLineColor()
for i=1,need do
local a,b=pts[i],pts[i+1]
local dx,dy=b.x-a.x,b.y-a.y
local len=math.sqrt(dx*dx+dy*dy)
local seg=YAPath.segs[i]
if len>=0.5 then
if not seg then
seg=yaNewGraph(len, YA_THICK, col)
if not seg then DBG("seg_new_fail"); break end
pcall(function() layer:AddChild(seg) end)
YAPath.segs[i]=seg
end
pcall(function()
seg.visible=true
seg:SetSize(len, YA_THICK)
seg:DrawRect(len, YA_THICK, 0, col, col)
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
-- 目的地标记（借鉴 Mod 的 DestIcon；用 GGraph 画实心菱形，不依赖 UI 包）
local function yaClearDest()
 local m=YAPath.destMark
 if m then
  pcall(function() m.visible=false; m:RemoveFromParent() end)
  pcall(function() if m.Dispose then m:Dispose() end end)
 end
 YAPath.destMark=nil
end
local function yaDrawDestMark(panel, targetWP)
 yaClearDest()
 pcall(function()
  local layer=panel and panel.ui_layer0
  local mm=yaMiniMap(panel)
  if not layer or not mm or not targetWP then return end
  local p=mm:WorldPos2MiniInt100(targetWP)
  if not p then return end
  local s=YA_THICK*2
  local col=yaGraphColor(1.0,0.85,0.2,0.95)
  local g=yaNewGraph(s, s, col)
  if not g then DBG("destmark_new_fail"); return end
  pcall(function() g:SetXY(p.x - s/2, p.y - s/2); g.rotation=45 end)
  layer:AddChild(g)
  YAPath.destMark=g
 end)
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
 local prog=yaProgress(hero, YAPath.pts, YAPath.cum)
 local total=YAPath.cum[#YAPath.cum]
 -- 到达：清理路线与目标标记
 if prog>=total-2 then
 yaClearSegs(); yaClearDest()
 YAPath.active=false; YAPath.pts=nil; YAPath.cum=nil; YAPath.world=nil
 YAPath.hideIdx=1; YAPath.lastHero=nil; YAPath.lastProg=nil; YAPath.stall=0
 DBG("path_arrived"); P("寻路完成")
 return
 end
 -- 位置变化时更新已走过的线段
 local moved=false
 if YAPath.lastHero then
 local ddx,ddz=hero.x-YAPath.lastHero.x,hero.y-YAPath.lastHero.y
 moved=((ddx*ddx+ddz*ddz)>=4.0)
 else
 moved=true
 end
 if moved then
 YAPath.lastHero=hero
 local idx=YAPath.hideIdx or 1
 if idx<1 then idx=1 end
 while (idx+1)<=#YAPath.pts and YAPath.cum[idx+1]<=prog+1 do
 local seg=YAPath.segs[idx]
 if seg then seg.visible=false end
 idx=idx+1
 end
 YAPath.hideIdx=idx
 end
 -- 停滞检测：手动移动/被挡/被打断导致长时间无进展 → 自动停止并清理
 if YAPath.lastProg and prog<=(YAPath.lastProg+1.0) then
 YAPath.stall=(YAPath.stall or 0)+1
 else
 YAPath.stall=0
 end
 YAPath.lastProg=prog
 if (YAPath.stall or 0)>=8 then
 yaClearSegs(); yaClearDest()
 YAPath.active=false; YAPath.pts=nil; YAPath.cum=nil; YAPath.world=nil
 YAPath.hideIdx=1; YAPath.lastHero=nil; YAPath.lastProg=nil; YAPath.stall=0
 DBG("path_stalled_stop"); P("寻路中断")
 return
 end
 end)
end
local function yaResetPath()
 yaClearSegs(); yaClearDest()
 YAPath.active=false; YAPath.pts=nil; YAPath.cum=nil; YAPath.world=nil
 YAPath.hideIdx=1; YAPath.lastHero=nil; YAPath.lastProg=nil; YAPath.stall=0
end
local function yaStart(panel, targetWP, skipDraw)
 local host=GameApp.Instance.GameData.Self.PlayerSelf
 if not host or not host.Skin then DBG("path_no_host"); P("寻路失败：未找到角色"); return false end
 local hx,hz=host.Skin.Position.x,host.Skin.Position.z
 local mx,mz=targetWP.x-hx,targetWP.z-hz
 if (mx*mx+mz*mz)<4 then DBG("path_too_near"); return false end
 -- debounce: 忽略瞬时重复与 1.2s 内同一目标
 local now=rt()
 if YAPath.lastAt and (now-YAPath.lastAt)<0.15 then return false end
 if YAPath.lastTarget and YAPath.lastAt and (now-YAPath.lastAt)<1.2 then
 local dx,dz=targetWP.x-YAPath.lastTarget.x,targetWP.z-YAPath.lastTarget.z
 if dx*dx+dz*dz<1.0 then return false end
 end
 YAPath.lastAt=now; YAPath.lastTarget={x=targetWP.x,z=targetWP.z}
 local tgt=CS.UnityEngine.Vector3(targetWP.x,0,targetWP.z)
 -- Movement first: never gate on path reachability. The game's own click-to-move
 -- entry (PlayerSelf:OnPathFinding) and its state entry both handle the target.
 local moved=false
 pcall(function() host:OnPathFinding(tgt); moved=true end)
 if not moved and host.State then
 pcall(function()
 local info=CS.HeroPathfindingInfo(); info.ArriveRd=1.5; info.EndPos=tgt
 host.State:OnHeroPathfinding(info); moved=true
 end)
 end
 if not moved then DBG("path_move_fail"); P("寻路失败：无法移动"); return false end
 DBG(string.format("path_move wp=(%.1f,%.1f)", tgt.x, tgt.z))
 -- 画目的地标记（到达/中断时清除）
 YAPath.stall=0; YAPath.lastProg=nil
 yaDrawDestMark(panel, tgt)
 -- Safety net: if the hero has not actually started moving, force the state entry.
 local sx,sz=hx,hz
 pcall(function()
 CS.XTimerManager.Instance:AddTimer("YAPathVerify", function()
 pcall(function()
 local h=GameApp.Instance.GameData.Self.PlayerSelf
 if not h or not h.Skin then return end
 local p=h.Skin.Position
 local vx,vz=p.x-sx,p.z-sz
 if (vx*vx+vz*vz)>1.0 then return end
 DBG("path_verify_retry")
 if h.State then
 local info=CS.HeroPathfindingInfo(); info.ArriveRd=1.5; info.EndPos=tgt
 h.State:OnHeroPathfinding(info)
 end
 pcall(function() h:OnPathFinding(tgt) end)
 end)
 end, 0.8, 1)
 end)
 if skipDraw then return true end
 -- Best-effort path line on the open map; drawing failures never block movement.
 local worldPts=nil
 pcall(function()
 local wm=GameApp.Instance.LevelManager.WorldMap.WorldMapManager
 local pf=wm.PathFinding or wm.pathFinding
 local list=pf:FindPathToArea(host.Skin.Position, tgt, 2.0)
 if list and list.Count and list.Count>0 then
 worldPts={}
 for j=0,list.Count-1 do
 worldPts[#worldPts+1]=list[j]
 if #worldPts>=256 then break end
 end
 end
 end)
 if worldPts and #worldPts>=1 then
 if #worldPts<2 then table.insert(worldPts,1,host.Skin.Position) end
 local pts,cum=yaBuildMini(worldPts, panel)
 if pts then
 yaClearSegs()
 YAPath.active=true; YAPath.panel=panel; YAPath.pts=pts; YAPath.cum=cum; YAPath.world=worldPts
 YAPath.hideIdx=1; YAPath.lastHero=nil; YAPath.stall=0; YAPath.lastProg=nil
 yaDrawSegs(panel, pts)
 if not YAPath.timer then
 YAPath.timer=true
 pcall(function() CS.XTimerManager.Instance:AddTimer("YAPathErase", yaEraseTick, 0.4, 100000) end)
 end
 DBG(string.format("path_start npts=%d", #pts))
 end
 else
 DBG("path_draw_none"); P("无可达路径，直线前往目标")
 -- 无寻路路径时用起终点直线生成可跟踪/可清理的路径（对应 Mod 的 DirectWalkWithNoPath）
 local lp={host.Skin.Position, tgt}
 local pts,cum=yaBuildMini(lp, panel)
 if pts then
 yaClearSegs()
 YAPath.active=true; YAPath.panel=panel; YAPath.pts=pts; YAPath.cum=cum; YAPath.world=lp
 YAPath.hideIdx=1; YAPath.lastHero=nil; YAPath.stall=0; YAPath.lastProg=nil
 yaDrawSegs(panel, pts)
 if not YAPath.timer then
 YAPath.timer=true
 pcall(function() CS.XTimerManager.Instance:AddTimer("YAPathErase", yaEraseTick, 0.4, 100000) end)
 end
 end
 end
 return true
end
-- Quick double-tap / double-click on the map triggers pathfinding.
-- Detected at the FairyGUI Stage layer (capture phase) so it does not depend on
-- which inner minimap child receives the touch, nor on the mapload pivot/bounds.
local TAP={lastT=-1e9,x=0,y=0,onMap=false,downX=0,downY=0,moved=false}
local function yaMapCtx()
  local ok,w=pcall(function() return uiMgr:GetWnd(UI_Tag.MiniMapWnd) end)
  if not ok or w==nil or w==1 or not w.isShowing or w._isHiding then return nil end
  local panel=w.ui_MinimapCom
  if not panel then return nil end
  local comp=panel.ui_minimap_com
  local layer0=panel.ui_layer0
  local mm=panel.MiniMap
  if not mm then
    local lm=GameApp.Instance.LevelManager
    mm=lm and lm.WorldMap and lm.WorldMap.MiniMap
  end
  if not comp or not layer0 or not mm then return nil end
  return panel,comp,layer0,mm
end
local function yaTouchOnMap(panel, comp)
  local ok,d=pcall(function() return Stage.inst.touchTarget end)
  if not ok or not d then return false end
  local ok2,g=pcall(function() return d.gOwner end)
  if not ok2 or not g then return false end
  local n=0
  while g do
    if g==comp or g==panel then return true end
    local okp,p=pcall(function() return g.parent end)
    if not okp then break end
    g=p; n=n+1
    if n>64 then break end
  end
  return false
end
local function yaTapBegin(ctx)
  local ip=ctx and ctx.inputEvent and ctx.inputEvent.position
  if not ip then return end
  TAP.downX=ip.x; TAP.downY=ip.y; TAP.moved=false; TAP.onMap=false
  local panel,comp=yaMapCtx()
  if not panel then return end
  local ok,tc=pcall(function() return Stage.inst.touchCount end)
  if ok and tc and tc>=2 then TAP.moved=true end
  TAP.onMap=yaTouchOnMap(panel,comp)
end
local function yaTapMove(ctx)
  if TAP.downX==nil then return end
  local ip=ctx and ctx.inputEvent and ctx.inputEvent.position
  if not ip then return end
  if math.abs(ip.x-TAP.downX)>20 or math.abs(ip.y-TAP.downY)>20 then TAP.moved=true end
end
local function yaTapEnd(ctx)
  local ip=ctx and ctx.inputEvent and ctx.inputEvent.position
  local wasMap=TAP.onMap; local moved=TAP.moved
  TAP.onMap=false; TAP.moved=false
  if not ip then return end
  if not wasMap or moved then DBG("tap_ignored"); return end
  local panel,comp,layer0,mm=yaMapCtx()
  if not panel or not layer0 or not mm then DBG("tap_no_ctx"); return end
  -- 单击地图位置触发寻路（拖动/双指已在上层过滤）
  local okl,lp=pcall(function() return layer0:GlobalToLocal(ip) end)
  if not okl or not lp then DBG("tap_local_fail"); return end
  local okw,wp=pcall(function() return mm:Mini2WorldPos(lp) end)
  if not okw or not wp then DBG("tap_world_fail"); return end
  local wx,wy,wz=wp.x,wp.y or 0,wp.z
  DBG(string.format("PATHTAP lp=(%.0f,%.0f) wp=(%.1f,%.1f)", lp.x, lp.y, wx, wz))
  -- defer pathfinding out of the touch callback to avoid an input-frame hitch
  pcall(function()
    CS.XTimerManager.Instance:AddTimer("YATapPath", function()
      pcall(function()
        local okr=yaStart(panel, CS.UnityEngine.Vector3(wx,wy,wz))
        DBG(string.format("PATHTAP_RUN ok=%s", tostring(okr)))
      end)
    end, 0.02, 1)
  end)
end
local function yaHookStage()
  if tonumber(cfgCached("autopath.ini","enabled",1))==0 then DBG("path_disabled"); return end
  if _G._yaStageTap then return end
  local ok=pcall(function()
    Stage.inst.onTouchBegin:AddCapture(yaTapBegin)
    Stage.inst.onTouchMove:AddCapture(yaTapMove)
    Stage.inst.onTouchEnd:AddCapture(yaTapEnd)
  end)
  if ok then _G._yaStageTap=true; DBG("stage_tap_attached")
  else DBG("stage_tap_fail") end
end
local function yaInstall(panel)
  if tonumber(cfgCached("autopath.ini","enabled",1))==0 then return end
  if not panel or panel._yaP2 then return end
  if not panel.ui_minimap_com then return end
  panel._yaP2=true
  YAPath.panel=panel
  pcall(yaHookStage)
  P("tap pathfinding mounted")
  if YAPath.active and YAPath.world and panel.ui_layer0 then
    local pts,cum=yaBuildMini(YAPath.world, panel)
    if pts then YAPath.panel=panel; YAPath.pts=pts; YAPath.cum=cum; YAPath.hideIdx=1; YAPath.lastHero=nil; yaDrawSegs(panel,pts) end
  end
  DBG("path2_installed doubletap")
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
if enabled==nil or tostring(enabled)=="" then return false end
local id2=string.lower(tostring(id))
for token in string.lower(tostring(enabled)):gmatch("[^,]+") do
local t=token:match("^%s*(.-)%s*$")
if t==id2 then return true end
end
return false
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

-- ===== 沙盒地图：复刻游戏地图（真实地形纹理 + 迷雾 + 玩家 + 地标）=====
-- 游戏把 C# 渲染好的 MinimapTex(2048x2048) 贴到 mapload，再叠 MinimapFogTex 迷雾与图标。
-- 这里把它降采样导成像素文件，App 端解析合成，尽量还原游戏地图外观。
-- 用闭包封装，只向外暴露 yaScheduleMini 一个局部，避免占用外层局部变量额度。
local yaScheduleMini = (function()
  local YAMini = {
    started=false, scheduled=false, timer=false, tick=0,
    texW=0, texH=0, sampleW=256, sampleH=256,
    worldKey="", readMode="none", interval=1.0, texEvery=8
  }
  local YA_MINI_FILE="ya_minimap.txt"
  local YA_FOG_FILE="ya_fog.txt"
  local YA_PLAYER_FILE="ya_player.txt"
  local YA_ICONS_FILE="ya_icons.txt"
  local YA_MINIPROBE="ya_miniprobe.txt"

  local function yaMiniObj()
    local lm=GameApp.Instance.LevelManager
    return lm and lm.WorldMap and lm.WorldMap.MiniMap
  end

  -- 把任意 Texture / RenderTexture 降采样读到 sw x sh 的 Color32 数组
  -- 路线：RenderTexture(small) <- Graphics.Blit(src) -> active -> Texture2D.ReadPixels -> GetPixels32
  function yaReadPixels32(src, sw, sh)
    if src==nil then return nil,"no_src" end
    local prev
    pcall(function() prev=CS.UnityEngine.RenderTexture.active end)
    local small=nil
    local okrt=pcall(function() small=CS.UnityEngine.RenderTexture(sw, sh, 0, CS.UnityEngine.RenderTextureFormat.ARGB32) end)
    if not okrt or not small then return nil,"no_rendertexture" end
    local okb=pcall(function() CS.UnityEngine.Graphics.Blit(src, small) end)
    if not okb then
      pcall(function() small:Release() end)
      return nil,"blit_fail"
    end
    pcall(function() CS.UnityEngine.RenderTexture.active = small end)
    local tex=nil
    local okt=pcall(function() tex=CS.UnityEngine.Texture2D(sw, sh, CS.UnityEngine.TextureFormat.RGBA32, false) end)
    if not okt or not tex then
      pcall(function() CS.UnityEngine.RenderTexture.active = prev end)
      pcall(function() small:Release() end)
      return nil,"no_texture2d"
    end
    local okr=pcall(function() tex:ReadPixels(CS.UnityEngine.Rect(0,0,sw,sh), 0, 0) end)
    pcall(function() tex:Apply() end)
    pcall(function() CS.UnityEngine.RenderTexture.active = prev end)
    pcall(function() small:Release() end)
    if not okr then return nil,"readpixels_fail" end
    local okp,px=pcall(function() return tex:GetPixels32() end)
    if not okp or not px then return nil,"getpixels32_fail" end
    return px,nil
  end

  -- 一行像素 -> RGB hex 串（做垂直翻转：Unity 纹理原点左下，App 位图原点左上）
  local function yaPixelRow(px, sw, sh, y)
    local srcY=sh-1-y
    local base=srcY*sw
    local t={}
    for x=0,sw-1 do
      local c=px[base+x]
      local r,g,b=0,0,0
      if c~=nil then pcall(function() r=tonumber(c.r) or 0; g=tonumber(c.g) or 0; b=tonumber(c.b) or 0 end) end
      t[x+1]=string.format("%02x%02x%02x", math.floor(r), math.floor(g), math.floor(b))
    end
    return table.concat(t)
  end

  -- 一行像素 -> 灰度 hex 串（迷雾用）
  local function yaPixelRowGray(px, sw, sh, y)
    local srcY=sh-1-y
    local base=srcY*sw
    local t={}
    for x=0,sw-1 do
      local c=px[base+x]
      local v=0
      if c~=nil then pcall(function() v=(tonumber(c.r) or 0)+(tonumber(c.g) or 0)+(tonumber(c.b) or 0) end) end
      v=math.floor(v/3)
      if v<0 then v=0 elseif v>255 then v=255 end
      t[x+1]=string.format("%02x", v)
    end
    return table.concat(t)
  end

  local function yaMiniHeader(kind)
    return "H|YAMAP3|"..YAMini.texW.."|"..YAMini.texH.."|"..YAMini.sampleW.."|"..YAMini.sampleH.."|"..kind.."|1|"..YAMini.worldKey
  end

  local function yaExportTerrain(obj)
    local tex=nil
    pcall(function() tex=obj.MinimapTex end)
    if not tex then return false,"no_minimaptex" end
    local tw,th=0,0
    pcall(function() tw=tonumber(tex.width) or 0; th=tonumber(tex.height) or 0 end)
    if tw>0 then YAMini.texW=tw end
    if th>0 then YAMini.texH=th end
    local sw,sh=YAMini.sampleW,YAMini.sampleH
    local px,err=yaReadPixels32(tex, sw, sh)
    if not px then return false,err end
    local lines={yaMiniHeader("terrain")}
    for y=0,sh-1 do lines[#lines+1]="R|"..y.."|"..yaPixelRow(px,sw,sh,y) end
    lines[#lines+1]="D|1"
    local okw=pcall(function() CS.System.IO.File.WriteAllText(dp().."/"..YA_MINI_FILE, table.concat(lines,"\n").."\n") end)
    return okw
  end

  local function yaExportFog(obj)
    local tex=nil
    pcall(function() tex=obj.MinimapFogTex end)
    if not tex then return false,"no_fogtex" end
    local sw,sh=YAMini.sampleW,YAMini.sampleH
    local px,err=yaReadPixels32(tex, sw, sh)
    if not px then return false,err end
    local lines={yaMiniHeader("fog")}
    for y=0,sh-1 do lines[#lines+1]="R|"..y.."|"..yaPixelRowGray(px,sw,sh,y) end
    lines[#lines+1]="D|1"
    local okw=pcall(function() CS.System.IO.File.WriteAllText(dp().."/"..YA_FOG_FILE, table.concat(lines,"\n").."\n") end)
    return okw
  end

  local function yaExportPlayer(obj)
    local host=GameApp.Instance.GameData.Self.PlayerSelf
    if not host or not host.Skin then return end
    local pos=host.Skin.Position
    local mx,my=0,0
    pcall(function() local p=obj:WorldPos2MiniInt100(pos); mx=p.x; my=p.y end)
    local ims=0
    pcall(function() ims=tonumber(obj.MinimapImgScale) or 0 end)
    local line=string.format("PX|%.1f|%.1f|%.1f|%.1f|%d|%d|%d|%d|%.4f",
      tonumber(pos.x) or 0, tonumber(pos.z) or 0, tonumber(mx) or 0, tonumber(my) or 0,
      YAMini.texW, YAMini.texH, YAMini.sampleW, YAMini.sampleH, ims or 0)
    pcall(function() CS.System.IO.File.WriteAllText(dp().."/"..YA_PLAYER_FILE, line.."\n") end)
  end

  local function yaExportIcons(obj)
    local list=nil
    pcall(function() list=obj.MiniMapIconList end)
    if not list then return end
    local n=0
    pcall(function() n=tonumber(list.Length) or 0 end)
    if n==0 then pcall(function() n=tonumber(list.Count) or 0 end) end
    local lines={}
    for i=0,n-1 do
      local d=nil
      pcall(function() d=list[i] end)
      if d~=nil then
        local ty,name,mxp,myp="?", "", 0, 0
        pcall(function() ty=d.type; if ty==nil then ty=d.Type end end)
        pcall(function() name=d.iconName; if name==nil then name=d.IconName end end)
        pcall(function() local p=obj:WorldPos2MiniInt100(d.pos); mxp=p.x; myp=p.y end)
        if name~=nil or ty~=nil then
          lines[#lines+1]=string.format("I|%s|%s|%.1f|%.1f", tostring(ty), tostring(name or ""), tonumber(mxp) or 0, tonumber(myp) or 0)
        end
      end
    end
    pcall(function() CS.System.IO.File.WriteAllText(dp().."/"..YA_ICONS_FILE, table.concat(lines,"\n")..(n>0 and "\n" or "")) end)
  end

  local function yaMiniProbe(obj)
    local report={"YAMINI_PROBE 1","world="..tostring(YAMini.worldKey)}
    pcall(function() if yaReflection then yaReflection(obj,"MiniMap",report) end end)
    pcall(function()
      local tex=obj.MinimapTex
      if tex~=nil then
        local tn="?"
        pcall(function() local t=tex:GetType(); tn=tostring(t.Name) end)
        local w,h=0,0
        pcall(function() w=tex.width; h=tex.height end)
        report[#report+1]="MinimapTex.type="..tn.." size="..tostring(w).."x"..tostring(h)
      else
        report[#report+1]="MinimapTex=NIL"
      end
    end)
    pcall(function()
      local ft=obj.MinimapFogTex
      if ft~=nil then
        local w,h=0,0
        pcall(function() w=ft.width; h=ft.height end)
        report[#report+1]="MinimapFogTex size="..tostring(w).."x"..tostring(h)
      else
        report[#report+1]="MinimapFogTex=NIL"
      end
    end)
    pcall(function()
      local tex=obj.MinimapTex
      local px,err=yaReadPixels32(tex, YAMini.sampleW, YAMini.sampleH)
      if px then
        local c0=px[0]
        local r,g,b=0,0,0
        pcall(function() r=tonumber(c0.r) or 0; g=tonumber(c0.g) or 0; b=tonumber(c0.b) or 0 end)
        report[#report+1]="readpixels=OK sample="..YAMini.sampleW.."x"..YAMini.sampleH.." px0="..math.floor(r)..","..math.floor(g)..","..math.floor(b)
        YAMini.readMode="ok"
      else
        report[#report+1]="readpixels=FAIL err="..tostring(err)
        YAMini.readMode="fail:"..tostring(err)
      end
    end)
    pcall(function()
      local host=GameApp.Instance.GameData.Self.PlayerSelf
      if host and host.Skin then
        local pos=host.Skin.Position
        local ok1,p1=pcall(function() return obj:WorldPos2MiniInt100(pos) end)
        local ok2,p2=pcall(function() return obj:WorldPos2Mini(pos) end)
        local s100="?"
        if ok1 and p1 then s100=string.format("%.1f,%.1f", tonumber(p1.x) or 0, tonumber(p1.y) or 0) end
        local sm="?"
        if ok2 and p2 then sm=string.format("%.1f,%.1f", tonumber(p2.x) or 0, tonumber(p2.y) or 0) end
        report[#report+1]=string.format("calib world=(%.1f,%.1f) mini100=(%s) mini=(%s)",
          tonumber(pos.x) or 0, tonumber(pos.z) or 0, s100, sm)
      end
    end)
    local sc="?"
    pcall(function() sc=tostring(obj:GetScale()) end)
    report[#report+1]="GetScale="..tostring(sc)
    pcall(function() CS.System.IO.File.WriteAllText(dp().."/"..YA_MINIPROBE, table.concat(report,"\n").."\n") end)
  end

  local function yaMiniStart()
    if YAMini.started then return end
    if not yaInSandbox() then return end
    if tonumber(cfgCached("yamap.ini","enabled",1))==0 then return end
    local obj=yaMiniObj()
    if not obj then return end
    YAMini.interval=tonumber(cfgCached("yamap.ini","interval",1.0)) or 1.0
    if YAMini.interval<1.0 then YAMini.interval=1.0 end
    local wt="?"
    pcall(function() wt=tostring(GameApp.Instance.GameData.CurLevelData.CurPlayModel) end)
    YAMini.worldKey=wt
    YAMini.started=true
    YAMini.tick=0
    pcall(function() yaMiniProbe(obj) end)
    pcall(function() yaExportTerrain(obj) end)
    pcall(function() yaExportFog(obj) end)
    pcall(function() yaExportPlayer(obj) end)
    pcall(function() yaExportIcons(obj) end)
    P("沙盒地图(复刻)启动: "..tostring(YAMini.readMode).." tex="..YAMini.texW.."x"..YAMini.texH)
    if not YAMini.timer then
      YAMini.timer=true
      pcall(function()
        CS.XTimerManager.Instance:AddTimer("YAMiniTick", function() pcall(yaMiniStep) end, YAMini.interval, 100000)
      end)
    end
  end

  local function yaMiniStep()
    if not YAMini.started then return end
    if not yaInSandbox() then return end
    if tonumber(cfgCached("yamap.ini","enabled",1))==0 then return end
    local obj=yaMiniObj()
    if not obj then return end
    YAMini.tick=YAMini.tick+1
    pcall(function() yaExportPlayer(obj) end)
    pcall(function() yaExportIcons(obj) end)
    if (YAMini.tick % math.max(1,YAMini.texEvery))==0 then
      pcall(function() yaExportTerrain(obj) end)
      pcall(function() yaExportFog(obj) end)
    end
  end

  return function()
    if YAMini.started or YAMini.scheduled then return end
    YAMini.scheduled=true
    pcall(function()
      CS.XTimerManager.Instance:AddTimer("YAMiniStart", function()
        YAMini.scheduled=false
        local showing=false
        pcall(function() showing=(uiMgr:IsShowing(UI_Tag.MiniMapWnd)==true) end)
        if not showing then pcall(yaMiniStart) end
      end, 4.0, 1)
    end)
  end
end)()

hookAuto("UI/MainWnd/LeftTopMapWnd/LeftTopMapWndAuto","LeftTopMapWnd",function(self)
startAutoAddLoop()
pcall(yaLoadModules)
pcall(yaScheduleSandboxMap)
pcall(yaScheduleMini)
pcall(yaHookStage)
end)
hookAuto("UI/MiniMap/MiniMapWnd/MiniMapWndAuto","MiniMapWnd",function(self)
startAutoAddLoop()
pcall(yaLoadModules)
pcall(yaScheduleMini)
pcall(yaHookStage)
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
pcall(function()
  CS.XTimerManager.Instance:AddTimer("YAAutoAddBoot",function() pcall(startAutoAddLoop) end,3,1)
end)
pcall(function()
  CS.XTimerManager.Instance:AddTimer("YALoadModulesBoot",function() pcall(yaLoadModules) end,3,1)
end)
P("inject v5 loaded: auto-add + double-tap pathfinding + sandbox map + Lua modules")

end
