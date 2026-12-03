
-- ================= INJECTED: YellowAmulet auto-detect (魔光护符位置/装备检测) =================
do
  local function __ya_scan()
    local ok, err = pcall(function()
      local bagData = GameApp and GameApp.Instance and GameApp.Instance.GameData
        and GameApp.Instance.GameData.Self and GameApp.Instance.GameData.Self.BagData
      if not bagData then return end
      local PREFAB = "yellowamulet"
      local equip = bagData:FindItemEquip(PREFAB)
      local total = 0
      local lines = {}
      local bags = {
        { Bag_Type.Equipbag,     "Equipbag/装备栏" },
        { Bag_Type.Inventorybag, "Inventorybag/背包" },
        { Bag_Type.Activeitembag,"Activeitembag/快捷栏" },
        { Bag_Type.Extrabag,     "Extrabag/额外背包" },
      }
      for _, b in ipairs(bags) do
        local inv = bagData:GetInventory(b[1])
        if inv and inv.ItemLst then
          local lst = inv.ItemLst
          for i = 0, lst.Count - 1 do
            local it = lst[i]
            if it and it.Prefab == PREFAB then
              total = total + (it.Count or it.Num or 1)
              table.insert(lines, string.format("    - %s index=%s count=%s gid=%s",
                b[2], tostring(it.Index), tostring(it.Count or it.Num),
                tostring(it.GlobalItemID or it.ItemObjId)))
            end
          end
        end
      end
      local head = string.format("[YADETECT] equipped=%s total=%d locations=%d",
        tostring((equip or 0) > 0), total, #lines)
      if RLog then RLog(head) end
      for _, l in ipairs(lines) do if RLog then RLog("[YADETECT]" .. l) end end
      if #lines == 0 then
        if RLog then RLog("[YADETECT]    all bags: yellowamulet NOT found") end
      end
    end)
    if not ok then
      if RLog then RLog("[YADETECT] scan error: " .. tostring(err)) end
    end
  end

  pcall(__ya_scan)
  pcall(function()
    GameApp.Instance:AddEventListener(GameMessage.UpdateBagIncrementData, function() __ya_scan() end)
  end)
  pcall(function()
    CS.XTimerManager.Instance:AddTimer("YellowAmuletDetect", function() __ya_scan() end, 1, 300)
  end)
  if RLog then RLog("[YADETECT] inject loaded, waiting for BagData...") end
end
-- ================= END INJECTED =================
