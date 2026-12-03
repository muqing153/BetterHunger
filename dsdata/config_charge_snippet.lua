
-- ================= INJECTED: 魔光护符 可配置自动充能 (yellowamulet + nightmarefuel) =================
-- 参数来自配置文件（APP 写入，实时读取）： yacharge.ini
--   threshold=50   count=1   enabled=1
-- 规则：装备栏魔光护符耐久百分比 < threshold% 时，自动消耗 count 个噩梦燃料充能
-- 动作：ClientPlayActionReq, ActionType=Starve.Com_Actions.Addnightmarefuel, TargetObjId=护符objid, CondItemObjId=燃料objid
do
  local PREFAB = "yellowamulet"
  local FUEL   = "nightmarefuel"
  local MAXUSE = 100
  local COOLDOWN = 5.0
  local VERIFY   = 3.0
  local MAXFAIL  = 3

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
    if RLog then RLog("[YAUTO] " .. table.concat(t, " ")) end
  end

  local function getCfgPath()
    local ok, dp = pcall(function() return CS.UnityEngine.Application.persistentDataPath end)
    if ok and dp then return dp .. "/yacharge.ini" end
    return nil
  end
  local function readCfg()
    local cfg = { threshold = 50, count = 1, enabled = true }
    local path = getCfgPath(); if not path then return cfg end
    local txt = nil
    pcall(function() txt = CS.System.IO.File.ReadAllText(path) end)
    if not txt and io then
      pcall(function() local f = io.open(path, "r"); if f then txt = f:read("*a"); f:close() end end)
    end
    if not txt then return cfg end
    local kv = {}
    for k, v in string.gmatch(txt, "([%w_]+)%s*=%s*([^\r\n]*)") do kv[k] = v end
    local function num(k, d) local n = tonumber(kv[k]); if n then return n end return d end
    cfg.threshold = math.max(1, math.min(100, num("threshold", 50)))
    cfg.count     = math.max(0, math.min(20, math.floor(num("count", 1))))
    if kv["enabled"] ~= nil then
      cfg.enabled = not (kv["enabled"] == "0" or kv["enabled"] == "false")
    end
    return cfg
  end

  local lastSendTime = 0
  local pending = nil
  local fails = 0
  local disabled = false
  local announced = false
  local lastCfgLog = 0

  local function nowT() local ok, v = pcall(function() return CS.UnityEngine.Time.time end); return ok and v or 0 end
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
  local function collectFuels(bagData)
    local list = {}
    local inv = bagData:GetInventory(Bag_Type.Inventorybag)
    if inv and inv.ItemLst then
      for i = 0, inv.ItemLst.Count - 1 do
        local it = inv.ItemLst[i]
        if it and it.Prefab == FUEL and (it.Count == nil or (tonumber(it.Count) or 1) > 0) then
          table.insert(list, it)
        end
      end
    end
    return list
  end
  local function sendOne(amulet, fuelObjId)
    local ok, err = pcall(function()
      local req = Starve.Client_Play_Action_Req()
      req.TargetObjId   = amulet.ItemObjId
      req.CondItemObjId = fuelObjId
      req.ActionType    = Starve.Com_Actions.Addnightmarefuel
      SendNetMsg(ClientMessageID.ClientPlayActionReq, req)
    end)
    if not ok then P("发送异常:", tostring(err)) end
    return ok
  end

  local function scan()
    if disabled then return end
    pcall(function()
      local bagData = getBagData(); if not bagData then return end
      local amulet = findAmulet(bagData)
      if not amulet then pending = nil; return end
      local cfg = readCfg()
      if not cfg.enabled then return end
      local ul = tonumber(amulet.UseLeft) or 0
      local pct = ul / MAXUSE
      local t = nowT()

      if not announced then
        announced = true
        P("可配置自动充能启动: 阈值", cfg.threshold, "% 数量", cfg.count, " 当前UseLeft=", ul, "(", string.format("%.0f%%", pct*100), ")")
      end

      if pending then
        if ul > pending.before then
          P("充能成功: UseLeft ", pending.before, "->", ul, " (+", ul - pending.before, ")")
          pending = nil; fails = 0; lastSendTime = t
          return
        elseif (t - pending.sentTime) < VERIFY then
          return
        else
          fails = fails + 1
          P("充能未生效: UseLeft仍=", ul, " 失败累计=", fails)
          pending = nil
          if fails >= MAXFAIL then disabled = true; P("连续失败达上限，停用自动充能"); return end
          return
        end
      end

      if pct >= (cfg.threshold / 100) then return end
      if (t - lastSendTime) < COOLDOWN then return end

      local fuels = collectFuels(bagData)
      local avail = 0
      for _, it in ipairs(fuels) do avail = avail + (tonumber(it.Count) or 1) end
      local toAdd = math.min(cfg.count, avail)
      if toAdd <= 0 then
        P("耐久", string.format("%.0f%%", pct*100), "<阈值", cfg.threshold, "% 但背包噩梦燃料不足(可用", avail, ")，跳过")
        return
      end
      local sent = 0
      for _, it in ipairs(fuels) do
        local q = tonumber(it.Count) or 1
        for _ = 1, q do
          if sent >= toAdd then break end
          sendOne(amulet, it.ItemObjId); sent = sent + 1
        end
        if sent >= toAdd then break end
      end
      lastSendTime = t
      pending = { sentTime = t, before = ul }
      P("耐久", string.format("%.0f%%", pct*100), "<阈值", cfg.threshold, "% -> 发送充能 x", sent, " (护符objid=", amulet.ItemObjId, ")")
    end)
  end

  local function tick() scan() end
  tick()
  pcall(function() GameApp.Instance:AddEventListener(GameMessage.UpdateBagIncrementData, function() tick() end) end)
  pcall(function() CS.XTimerManager.Instance:AddTimer("YAAutoCharge", function() tick() end, 1, 100000) end)
  P("可配置自动充能已加载 (读取 yacharge.ini, 默认阈值50%/数量1)")
end
-- ================= END 可配置自动充能 =================
