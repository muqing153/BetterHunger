
-- ===== INJECTED: 大地图点击寻路 (autopath) =====
do
  local function LogOn()
    local ok, dp = pcall(function() return CS.UnityEngine.Application.persistentDataPath end)
    if not ok or not dp then return true end
    local txt
    pcall(function() txt = CS.System.IO.File.ReadAllText(dp .. "/logcfg.ini") end)
    if txt and txt:find("log%s*=%s*0") then return false end
    return true
  end
  local function P(...)
    if not LogOn() then return end
    local t = {}
    for i = 1, select('#', ...) do t[i] = tostring(select(i, ...)) end
    if RLog then RLog("[YAPATH] " .. table.concat(t, " ")) end
  end
  local function cfgEnabled()
    local ok, dp = pcall(function() return CS.UnityEngine.Application.persistentDataPath end)
    if not ok or not dp then return true end
    local txt
    pcall(function() txt = CS.System.IO.File.ReadAllText(dp .. "/autopath.ini") end)
    if not txt then return true end
    if txt:find("enabled%s*=%s*0") then return false end
    return true
  end
  local function bigMapOpen()
    local ok, v = pcall(function() return uiMgr:IsShowing(UI_Tag.MiniMapWnd) end)
    return ok and v
  end
  local function walkTo(wp, radius)
    local Host = GameApp.Instance.GameData.Self.PlayerSelf
    if not Host or not Host.Skin or not Host.State then return false end
    local info = CS.HeroPathfindingInfo()
    info.ArriveRd = radius or 1.5
    info.EndPos = wp
    Host.State:OnHeroPathfinding(info)
    return true
  end

  local ok, Panel = pcall(require, "UI.Common.Components.MiniMapComPanel")
  if ok and Panel and Panel.Init then
    local origInit = Panel.Init
    Panel.Init = function(self, size, bHideFar)
      origInit(self, size, bHideFar)
      if self._yaPathHooked then return end
      self._yaPathHooked = true
      pcall(function()
        local downX, downY, moved
        self.ui_minimap_com.onTouchBegin:Add(function()
          local sp = Stage.inst.touchPosition
          downX, downY, moved = sp.x, sp.y, false
        end)
        self.ui_minimap_com.onTouchMove:Add(function()
          if downX == nil then return end
          local sp = Stage.inst.touchPosition
          if math.abs(sp.x - downX) > 16 or math.abs(sp.y - downY) > 16 then moved = true end
        end)
        self.ui_minimap_com.onTouchEnd:Add(function()
          if moved or downX == nil then moved = nil; downX = nil; return end
          downX = nil
          if not bigMapOpen() then return end
          if not cfgEnabled() then return end
          pcall(function()
            local sp = Stage.inst.touchPosition
            local layerPos = self.ui_layer0:GlobalToLocal(sp)
            local wp = self.MiniMap:Mini2WorldPos(layerPos)
            if walkTo(wp, 1.5) then
              P("点击寻路 -> 世界坐标", string.format("(%.1f, %.1f)", wp.x, wp.z))
            end
          end)
        end)
      end)
    end
    P("大地图点击寻路 已注入")
  else
    P("注入失败: 未找到 MiniMapComPanel")
  end
end
-- ===== END 大地图点击寻路 =====
