
-- PATH TEST v2: 在大地图/雷达面板 Init(进世界后) 时执行核心寻路移动 +2(x)，并用定时器采样坐标
do
  local sent = false
  local function W(line)
    pcall(function()
      local dp = CS.UnityEngine.Application.persistentDataPath
      local f = dp .. "/ya_pathtest_result.txt"
      local old = ""
      pcall(function() old = CS.System.IO.File.ReadAllText(f) end)
      CS.System.IO.File.WriteAllText(f, (old or "") .. line .. "\n")
    end)
  end
  local ok, Panel = pcall(require, "UI.Common.Components.MiniMapComPanel")
  if ok and Panel and Panel.Init then
    local origInit = Panel.Init
    Panel.Init = function(self, size, bHideFar)
      origInit(self, size, bHideFar)
      if self._yaPT then return end
      self._yaPT = true
      pcall(function()
        local Host = GameApp.Instance and GameApp.Instance.GameData and GameApp.Instance.GameData.Self and GameApp.Instance.GameData.Self.PlayerSelf
        if not Host or not Host.Skin or not Host.State then W("PANEL_INIT no host") return end
        local sp = Host.Skin.Position
        local tgt = CS.UnityEngine.Vector3(sp.x + 2.0, sp.y, sp.z)
        local info = CS.HeroPathfindingInfo()
        info.ArriveRd = 1.0
        info.EndPos = tgt
        Host.State:OnHeroPathfinding(info)
        sent = true
        W(string.format("SENT start=(%.2f,%.2f) tgt=(%.2f,%.2f)", sp.x, sp.z, tgt.x, tgt.z))
        -- 进世界后管理器已就绪，注册采样定时器
        pcall(function()
          CS.XTimerManager.Instance:AddTimer("YAPTPoll", function()
            pcall(function()
              local h = GameApp.Instance.GameData.Self.PlayerSelf
              if h and h.Skin then
                local p = h.Skin.Position
                W(string.format("POS=(%.2f,%.2f)", p.x, p.z))
              end
            end)
          end, 1, 12)
        end)
      end)
    end
  else
    W("require Panel failed")
  end
end
