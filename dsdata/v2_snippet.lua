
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

  -- ===== 用窗口 OnInit（FairyGUI 生命周期，进世界/打开地图必调）挂钩 =====
  local function patchOnInit(id, handler)
    local rf=__DISTILLER.FACTORIES[id]
    if not rf then DBG("no_factory "..id); return end
    __DISTILLER.FACTORIES[id]=function(require)
      local cls=rf(require)
      pcall(function()
        if cls and cls.OnInit and not cls._yaOnInit then
          cls._yaOnInit=true
          local oi=cls.OnInit
          cls.OnInit=function(self,...)
            oi(self,...)
            pcall(function() handler(self) end)
          end
        end
      end)
      return cls
    end
    DBG("wrapped "..id)
  end
  patchOnInit("UI/MainWnd/LeftTopMapWnd/LeftTopMapWnd", function(self)
    startChargeLoop()
  end)
  patchOnInit("UI/MiniMap/MiniMapWnd/MiniMapWnd", function(self)
    startChargeLoop()
    if self.ui_MinimapCom then addPathListener(self.ui_MinimapCom) end
  end)
  P("注入v3已装载(窗口OnInit挂钩)")
end
