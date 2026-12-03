
-- ================= INJECTED: 魔光护符 自动充能 (yellowamulet + nightmarefuel) =================
-- 规则：装备栏魔光护符耐久 < 90% 时，自动消耗 1 个噩梦燃料(nightmarefuel)为其充能
-- 动作：ClientPlayActionReq, ActionType=Starve.Com_Actions.Addnightmarefuel
--       优先目标=护符objid，失败自动改用玩家objid；带自检/冷却/失败上限，耐久>=90%不触发
do
  local PREFAB   = "yellowamulet"
  local FUEL     = "nightmarefuel"
  local MAXUSE   = 100          -- 魔光护符耐久上限
  local RATIO    = 0.90         -- 触发阈值 90%
  local COOLDOWN = 5.0          -- 两次尝试最小间隔(秒)
  local VERIFY   = 3.0          -- 发送后等待验证(秒)
  local MAXFAIL  = 3            -- 连续失败上限，达到则停用

  local function P(...)
    local t = {}
    for i = 1, select('#', ...) do t[i] = tostring(select(i, ...)) end
    if RLog then RLog("[YAUTO] " .. table.concat(t, " ")) end
  end

  local lastSendTime = 0
  local pending      = nil      -- {sentTime, beforeUseLeft, targetIndex}
  local fails        = 0
  local disabled     = false
  local announced    = false

  local function nowT()
    local ok, v = pcall(function() return CS.UnityEngine.Time.time end)
    return ok and v or 0
  end
  local function getBagData()
    return GameApp and GameApp.Instance and GameApp.Instance.GameData
      and GameApp.Instance.GameData.Self and GameApp.Instance.GameData.Self.BagData
  end
  local function findAmulet(bagData)
    local eq = bagData:GetInventory(Bag_Type.Equipbag)
    if eq and eq.ItemLst then
      for i = 0, eq.ItemLst.Count - 1 do
        local it = eq.ItemLst[i]
        if it and it.Prefab == PREFAB then return it end
      end
    end
    return nil
  end
  local function findFuel(bagData)
    local inv = bagData:GetInventory(Bag_Type.Inventorybag)
    if inv and inv.ItemLst then
      for i = 0, inv.ItemLst.Count - 1 do
        local it = inv.ItemLst[i]
        if it and it.Prefab == FUEL and (it.Count == nil or it.Count > 0) then return it end
      end
    end
    return nil
  end
  local function playerObjId()
    local ok, v = pcall(function() return GameApp.Instance.UnitManager.Self.Data.UserObjId end)
    return ok and v or 0
  end
  local function trySend(amulet, fuel, targetIndex)
    local targets = { amulet.ItemObjId, playerObjId() }
    local target = targets[targetIndex] or amulet.ItemObjId
    local ok, err = pcall(function()
      local req = Starve.Client_Play_Action_Req()
      req.TargetObjId    = target
      req.CondItemObjId  = fuel.ItemObjId
      req.ActionType     = Starve.Com_Actions.Addnightmarefuel
      SendNetMsg(ClientMessageID.ClientPlayActionReq, req)
    end)
    if ok then return true, target end
    P("发送异常:", tostring(err)); return false, target
  end

  local function scan()
    if disabled then return end
    pcall(function()
      local bagData = getBagData(); if not bagData then return end
      local amulet = findAmulet(bagData)
      if not amulet then pending = nil; return end
      local ul = tonumber(amulet.UseLeft) or 0
      local pct = ul / MAXUSE
      local t = nowT()

      if not announced then
        announced = true
        P("开始监控魔光护符: UseLeft=", ul, "(", string.format("%.0f%%", pct*100), ") 阈值90%")
      end

      -- 验证上一发
      if pending then
        if ul > pending.beforeUseLeft then
          P("充能成功: UseLeft ", pending.beforeUseLeft, "->", ul, " (目标", pending.targetIndex, ")")
          pending = nil; fails = 0; lastSendTime = t
          return
        elseif (t - pending.sentTime) < VERIFY then
          return
        else
          fails = fails + 1
          P("充能未生效(目标", pending.targetIndex, "), UseLeft仍=", ul, " 失败累计=", fails)
          local nextIdx = pending.targetIndex + 1
          pending = nil
          if fails >= MAXFAIL then
            disabled = true; P("连续失败达上限，已停用自动充能(请检查目标/动作)"); return
          end
          if nextIdx <= 2 then
            local fuel = findFuel(bagData)
            if fuel then
              lastSendTime = t
              local ok, tgt = trySend(amulet, fuel, nextIdx)
              if ok then
                pending = { sentTime = t, beforeUseLeft = ul, targetIndex = nextIdx }
                P("改用备用目标", nextIdx, "objid=", tgt, " 重发充能, 燃料objid=", fuel.ItemObjId)
              end
            end
          end
          return
        end
      end

      -- 耐久>=90% 不充
      if pct >= RATIO then return end
      -- 冷却
      if (t - lastSendTime) < COOLDOWN then return end

      local fuel = findFuel(bagData)
      if not fuel then
        P("耐久", string.format("%.0f%%", pct*100), "<90% 但背包无噩梦燃料，跳过"); return
      end
      lastSendTime = t
      local ok, tgt = trySend(amulet, fuel, 1)
      if ok then
        pending = { sentTime = t, beforeUseLeft = ul, targetIndex = 1 }
        P("耐久", string.format("%.0f%%", pct*100), "<90% -> 发送充能: 护符objid=", amulet.ItemObjId,
          " 燃料objid=", fuel.ItemObjId, " 目标=", tgt, " (Addnightmarefuel)")
      end
    end)
  end

  local function tick() scan() end
  tick()
  pcall(function()
    GameApp.Instance:AddEventListener(GameMessage.UpdateBagIncrementData, function() tick() end)
  end)
  pcall(function()
    CS.XTimerManager.Instance:AddTimer("YAAutoCharge", function() tick() end, 1, 100000)
  end)
  P("自动充能已加载 (Addnightmarefuel), 阈值90%, 冷却", COOLDOWN, "s, 失败上限", MAXFAIL)
end
-- ================= END 自动充能 =================
