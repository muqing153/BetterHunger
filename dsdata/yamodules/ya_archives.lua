-- BetterHunger 模块: 导出沙盒存档列表 + 进入世界后的玩家/世界数据
-- 输出到游戏 files 目录:
--   ya_archives.json  机器可读, 含存档列表/世界/玩家/瓦片
--   ya_archives.txt   人读摘要
-- 隐私: 不导出存档分享密码 Password、房间 URL、房间 Token。
-- 配置: files/yaarchives.ini  enabled=1  interval=15
do
  local YA = _G.YA
  local function dp()
    if YA and YA.persistentDataPath then
      local ok, v = pcall(YA.persistentDataPath)
      if ok and v then return v end
    end
    local ok, v = pcall(function() return CS.UnityEngine.Application.persistentDataPath end)
    return ok and v or nil
  end

  local function log(...)
    if YA and YA.log then pcall(YA.log, ...) end
  end

  local function cfg(key, def)
    if YA and YA.cfg then
      local ok, v = pcall(YA.cfg, "yaarchives.ini", key, def)
      if ok and v ~= nil then return v end
    end
    return def
  end

  local function readFile(name)
    local d = dp(); if not d then return nil end
    local s
    pcall(function() s = CS.System.IO.File.ReadAllText(d .. "/" .. name) end)
    return s
  end

  local function writeFile(name, text)
    local d = dp(); if not d then return false end
    local ok = pcall(function()
      CS.System.IO.File.WriteAllText(d .. "/" .. name, text)
    end)
    return ok
  end

  -- 安全读取字段: 兼容 Lua 表与 C# userdata(属性缺失会抛异常)
  local function field(o, ...)
    if o == nil then return nil end
    for i = 1, select('#', ...) do
      local k = select(i, ...)
      local ok, v = pcall(function() return o[k] end)
      if ok and v ~= nil then return v end
    end
    return nil
  end

  local function sval(v)
    local t = type(v)
    if t == "number" or t == "string" or t == "boolean" then return v end
    return nil
  end

  local function text(v)
    if v == nil then return nil end
    local s = sval(v)
    if s ~= nil then return s end
    local ok, r = pcall(tostring, v)
    return ok and r or nil
  end

  local function esc(s)
    s = tostring(s)
    s = s:gsub("\\", "\\\\")
    s = s:gsub('"', '\\"')
    s = s:gsub("\n", "\\n")
    s = s:gsub("\r", "\\r")
    s = s:gsub("\t", "\\t")
    s = s:gsub("[%c]", function(c)
      return string.format("\\u%04x", string.byte(c))
    end)
    return s
  end

  local function encNum(v)
    local mt = math.type and math.type(v)
    if mt == "integer" then return string.format("%d", v) end
    if v ~= v then return "null" end
    if v == math.huge or v == -math.huge then return "null" end
    if v == math.floor(v) and math.abs(v) <= 9007199254740992 then
      return string.format("%.0f", v)
    end
    return string.format("%.14g", v)
  end

  local function enc(v)
    local t = type(v)
    if t == "nil" then return "null" end
    if t == "boolean" then return v and "true" or "false" end
    if t == "number" then return encNum(v) end
    if t == "string" then return '"' .. esc(v) .. '"' end
    if t == "table" then
      local n = #v
      if n > 0 then
        local out = {}
        for i = 1, n do out[i] = enc(v[i]) end
        return "[" .. table.concat(out, ",") .. "]"
      end
      if next(v) == nil then return "{}" end
      local out = {}
      for k, x in pairs(v) do
        if type(k) ~= "string" then k = tostring(k) end
        out[#out + 1] = '"' .. esc(k) .. '":' .. enc(x)
      end
      return "{" .. table.concat(out, ",") .. "}"
    end
    return "null"
  end

  local function encList(list)
    if type(list) ~= "table" then return "[]" end
    local out = {}
    for i = 1, #list do out[i] = enc(list[i]) end
    return "[" .. table.concat(out, ",") .. "]"
  end

  -- 模组: ModList 只有 Id, 名称从配置对象补齐
  local function modsOf(sb)
    local out = {}
    local ml = field(sb, "ModList")
    if type(ml) == "table" then
      for _, m in ipairs(ml) do
        local id = field(m, "Id", "id")
        local name
        pcall(function()
          local mo = PersonalWorldModel.GetSandBoxModObj(id)
          name = field(mo, "Name")
        end)
        out[#out + 1] = { id = id, name = name }
      end
    end
    return out
  end

  -- 存档统计(infoList 里是配置表 + 数值)
  local function statsOf(sb)
    local out = {}
    local infos = field(sb, "infoList")
    if type(infos) == "table" then
      for _, it in ipairs(infos) do
        local c = field(it, "Config")
        out[#out + 1] = {
          id = field(c, "ID", "Id"),
          name = field(c, "Name", "Descriptions", "Describe"),
          num = field(it, "Num"),
        }
      end
    end
    return out
  end

  local function archiveOf(sb)
    local resDic = field(sb, "ResourceDic")
    local res = nil
    if type(resDic) == "table" then
      res = {}
      for k, v in pairs(resDic) do
        res[tostring(k)] = text(v)
      end
    end
    return {
      id = field(sb, "Id"),
      name = field(sb, "Name"),
      index = field(sb, "Index"),
      theme = field(sb, "Theme"),
      themeId = field(sb, "ThemeId"),
      difficulty = field(sb, "Difficulty"),
      power = field(sb, "Power"),
      season = field(sb, "Season"),
      day = field(sb, "Day"),
      gameTime = field(sb, "GameTime"),
      mapType = field(sb, "MapType"),
      sourceType = field(sb, "SourceType"),
      maxPlayerNum = field(sb, "MaxPlayerNum"),
      sharePlayerCount = field(sb, "SharePlayerCount"),
      isShare = field(sb, "IsShare"),
      isSleep = field(sb, "IsSleep"),
      isDeath = field(sb, "IsDeath"),
      state = text(field(sb, "State")),
      activeItemId = field(sb, "ActiveItemId"),
      activeItemCount = field(sb, "ActiveItemCount"),
      activeCount = field(sb, "ActiveCount"),
      closeApplyNotify = field(sb, "CloseApplyNotify"),
      resource = res,
      mods = modsOf(sb),
      stats = statsOf(sb),
    }
  end

  -- 坐骑是 C# userdata, 先读常见字段, 失败再反射未知属性
  local function mountOf(m)
    if m == nil then return nil end
    local out = {}
    for _, k in ipairs({ "Id", "Prefab", "Name", "Level", "Exp", "BreakLevel", "SkinId", "MaxLevel" }) do
      local v = sval(field(m, k))
      if v ~= nil then out[k] = v end
    end
    if next(out) == nil then
      pcall(function()
        local t = m:GetType()
        local props = t:GetProperties()
        for i = 0, props.Length - 1 do
          local n = props[i] and props[i].Name
          if n then
            local v = sval(field(m, n))
            if v ~= nil then out[n] = v end
          end
        end
      end)
    end
    if next(out) == nil then out._raw = text(m) end
    return out
  end

  local function playerOf()
    local pd
    pcall(function() pd = PersonalWorldModel.GetPlayerWorldData() end)
    if pd == nil then return nil end
    local role = field(pd, "RoleObj")
    local equip = {}
    local eq = field(role, "EquipWeapon")
    if type(eq) == "table" then
      for i = 1, #eq do equip[i] = text(eq[i]) end
    end
    local bag = {}
    local bagItems = field(pd, "BagItems")
    if type(bagItems) == "table" then
      for i = 1, #bagItems do
        local it = bagItems[i]
        bag[i] = { prefab = field(it, "Prefab"), num = field(it, "Num", "Count") }
      end
    end
    return {
      health = field(role, "Health"), healthMax = field(role, "HealthMax"),
      hunger = field(role, "Hunger"), hungerMax = field(role, "HungerMax"),
      sanity = field(role, "Sanity"), sanityMax = field(role, "SanityMax"),
      equipWeapon = equip,
      bagItems = bag,
      mount = mountOf(field(pd, "MountObj")),
    }
  end

  local function worldOf()
    local out = {}
    local wd
    pcall(function() wd = ChangeWorldModel.GetWorldData() end)
    if wd ~= nil then
      for _, k in ipairs({
        "WorldType", "WorldId", "IsSameWorld", "RoleId", "DungeonId",
        "IsPrison", "Mode", "Theme", "MapId", "EnterType", "Season",
        "ServerId", "Version", "PartitionId", "DirectPreload",
        "RlpJumpFloor", "ErrorCode", "Reconnect",
      }) do
        local v = text(field(wd, k))
        if v ~= nil then out[k] = v end
      end
      -- 只标记凭证是否存在, 不落盘
      out.hasUrl = field(wd, "URL") ~= nil
      out.hasToken = field(wd, "Token") ~= nil
    end
    pcall(function()
      out.curPlayModel = text(GameApp.Instance.GameData.CurLevelData.CurPlayModel)
    end)
    pcall(function()
      local wm = GameApp.Instance.LevelManager.WorldMap.WorldMapManager
      out.mapWidth = tonumber(field(wm and wm.worldGen, "MapWidth")) or tonumber(field(wm, "MapWidth"))
      out.mapHeight = tonumber(field(wm and wm.worldGen, "MapHeight")) or tonumber(field(wm, "MapHeight"))
    end)
    pcall(function()
      local sd = PersonalWorldModel.GetSeasonData()
      if sd ~= nil then
        out.seasonLeftDay = field(sd, "Day")
        out.seasonEndTime = field(sd, "SeasonEndTime")
        out.seasonTheme = field(field(sd, "ThemeObj"), "Name")
      end
    end)
    return out
  end

  -- 瓦片数据来自现有 yamap 模块; 这里把元信息与 RLE 行一起嵌入 JSON
  local function tilesOf()
    local txt = readFile("ya_tiles.txt")
    if txt == nil or txt == "" then
      return { file = "ya_tiles.txt", present = false }
    end
    local nl = txt:find("[\r\n]")
    local head, rest
    if nl then
      head = txt:sub(1, nl - 1)
      rest = txt:sub(nl + 1)
    else
      head = txt
      rest = ""
    end
    local p = {}
    for seg in (head or ""):gmatch("[^|]+") do p[#p + 1] = seg end
    local rows = {}
    for line in (rest or ""):gmatch("[^\r\n]+") do
      if line ~= "" then rows[#rows + 1] = line end
    end
    return {
      file = "ya_tiles.txt",
      present = true,
      format = p[2],
      width = tonumber(p[3]),
      height = tonumber(p[4]),
      x0 = tonumber(p[5]),
      y0 = tonumber(p[6]),
      mode = p[7],
      done = p[8] == "1",
      world = p[9],
      strategy = p[10],
      rows = rows,
    }
  end

  local function safe(v)
    if v == nil then return "" end
    local s = tostring(v)
    return s:gsub("|", "/")
  end

  local function exportAll()
    local list = {}
    pcall(function() list = PersonalWorldModel.GetSandBoxList() or {} end)

    local archives = {}
    for _, sb in ipairs(list) do
      archives[#archives + 1] = archiveOf(sb)
    end

    local docs = {
      generatedAt = (os.date and os.date("%Y-%m-%d %H:%M:%S")) or "",
      unixTime = (os.time and os.time()) or 0,
      archiveCount = #archives,
      archives = archives,
      world = worldOf(),
      player = playerOf() or {},
      tiles = tilesOf(),
    }

    local json = "{\n"
      .. '"generatedAt":' .. enc(docs.generatedAt) .. ",\n"
      .. '"unixTime":' .. encNum(docs.unixTime) .. ",\n"
      .. '"archiveCount":' .. encNum(docs.archiveCount) .. ",\n"
      .. '"archives":' .. encList(docs.archives) .. ",\n"
      .. '"world":' .. enc(docs.world) .. ",\n"
      .. '"player":' .. enc(docs.player) .. ",\n"
      .. '"tiles":' .. enc(docs.tiles) .. "\n}"
    local okJson = writeFile("ya_archives.json", json)

    -- 人读摘要
    local lines = {
      "YAARCHIVES|" .. tostring(docs.generatedAt),
      "COUNT|" .. tostring(docs.archiveCount),
    }
    for _, a in ipairs(archives) do
      lines[#lines + 1] = string.format(
        "A|%s|%s|idx=%s|theme=%s|diff=%s|power=%s|season=%s|day=%s|maxp=%s|share=%s|state=%s",
        safe(a.id), safe(a.name), safe(a.index), safe(a.theme), safe(a.difficulty),
        safe(a.power), safe(a.season), safe(a.day), safe(a.maxPlayerNum),
        safe(a.sharePlayerCount), safe(a.state))
    end
    local p = docs.player
    if p and p.health ~= nil then
      lines[#lines + 1] = string.format("P|hp=%s/%s|hunger=%s/%s|sanity=%s/%s",
        safe(p.health), safe(p.healthMax), safe(p.hunger), safe(p.hungerMax),
        safe(p.sanity), safe(p.sanityMax))
    else
      lines[#lines + 1] = "P|not_in_world"
    end
    local w = docs.world
    lines[#lines + 1] = string.format("W|type=%s|world=%s|season=%s|map=%sx%s",
      safe(w.WorldType), safe(w.WorldId), safe(w.Season), safe(w.mapWidth), safe(w.mapHeight))
    local t = docs.tiles
    if t.present then
      lines[#lines + 1] = string.format("T|%s|%sx%s|mode=%s|done=%s", safe(t.file),
        safe(t.width), safe(t.height), safe(t.mode), safe(t.done))
    else
      lines[#lines + 1] = "T|missing (" .. safe(t.file) .. ")"
    end
    local okTxt = writeFile("ya_archives.txt", table.concat(lines, "\n") .. "\n")

    log("archives export n=" .. tostring(#archives) .. " json=" .. tostring(okJson) .. " txt=" .. tostring(okTxt))
  end

  local started = false
  local function start()
    if started then return end
    started = true
    if tonumber(cfg("enabled", 1)) == 0 then
      log("archives disabled")
      return
    end
    local interval = tonumber(cfg("interval", 30)) or 30
    if interval < 5 then interval = 5 end

    local ok = pcall(function()
      CS.XTimerManager.Instance:AddTimer("YAArchivesStart", function() pcall(exportAll) end, 1, 1)
    end)
    if not ok then pcall(exportAll) end

    pcall(function()
      CS.XTimerManager.Instance:AddTimer("YAArchivesTick", function() pcall(exportAll) end, interval, 100000)
    end)
  end

  start()
end