
-- ================= INJECTED: YellowAmulet durability PROBE v2 (continuous, read-only) =================
do
  local function P(...)
    local t = {}
    for i = 1, select('#', ...) do t[i] = tostring(select(i, ...)) end
    if RLog then RLog("[YAPROBE] " .. table.concat(t, " ")) end
  end
  local tries = 0
  local function scan()
    tries = tries + 1
    pcall(function()
      local bagData = GameApp and GameApp.Instance and GameApp.Instance.GameData
        and GameApp.Instance.GameData.Self and GameApp.Instance.GameData.Self.BagData
      if not bagData then P("tries=", tries, " no BagData") return end
      local lm = require("Model.GlobalItemModel")
      local eq = bagData:GetInventory(Bag_Type.Equipbag)
      local found = false
      if eq and eq.ItemLst then
        for i = 0, eq.ItemLst.Count - 1 do
          local it = eq.ItemLst[i]
          if it and it.Prefab == "yellowamulet" then
            found = true
            P("tries=", tries, " AMULET UseLeft=", it.UseLeft, "IsUseLeft=", it.IsUseLeft,
              "ItemObjId=", it.ItemObjId, "Count=", it.Count, "ItemType=", it.ItemType)
            for _, f in ipairs({"MaxUseLeft","UseMax","MaxUse","MaxDurability",
                                 "DurabilityMax","MaxUsePercent","MaxUses","UseLeftMax","TotalUse"}) do
              local ok, v = pcall(function() return it[f] end)
              if ok and v ~= nil then P("  item." .. f .. "=", v) end
            end
            local okc, cfg = pcall(function() return lm.GetConfigByPrefab("yellowamulet") end)
            if okc and cfg then
              P("  cfg type=", type(cfg))
              if type(cfg) == "table" then
                local n = 0
                for k, v in pairs(cfg) do
                  P("   cfg." .. tostring(k) .. "=", v); n = n + 1
                  if n > 80 then break end
                end
              else
                for _, f in ipairs({"MaxUseLeft","UseMax","MaxDurability","DurabilityMax",
                                     "UseMax","MaxUses","UseLeft","UseMaxLeft","TotalUse"}) do
                  local ok, v = pcall(function() return cfg[f] end)
                  if ok and v ~= nil then P("   cfg." .. f .. "=", v) end
                end
              end
            else
              P("  cfg unavailable:", tostring(cfg))
            end
          end
        end
      end
      local inv = bagData:GetInventory(Bag_Type.Inventorybag)
      local fuelCnt = 0
      if inv and inv.ItemLst then
        for i = 0, inv.ItemLst.Count - 1 do
          local it = inv.ItemLst[i]
          if it and it.Prefab == "nightmarefuel" then
            fuelCnt = fuelCnt + (it.Count or 1)
            P("FUEL index=", it.Index, "objid=", it.ItemObjId, "count=", it.Count)
          end
        end
      end
      local eqCount = (eq and eq.ItemLst and eq.ItemLst.Count) or "nil"
      if not found then
        P("tries=", tries, " no-amulet-yet equipCount=", eqCount, " fuel=", fuelCnt)
      else
        P("tries=", tries, " FUEL total=", fuelCnt)
      end
    end)
  end
  local function tick()
    if tries > 150 then return end
    scan()
  end
  tick()
  pcall(function()
    GameApp.Instance:AddEventListener(GameMessage.UpdateBagIncrementData, function() tick() end)
  end)
  pcall(function()
    CS.XTimerManager.Instance:AddTimer("YAProbe", function() tick() end, 1, 150)
  end)
  if RLog then RLog("[YAPROBE] probe v2 loaded") end
end
-- ================= END PROBE v2 =================
