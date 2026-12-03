
-- MARKER TEST
do
  local ok, err = pcall(function()
    local dp = CS.UnityEngine.Application.persistentDataPath
    CS.System.IO.File.WriteAllText(dp .. "/ya_marker.txt", "ran@" .. tostring(CS.UnityEngine.Time.time) .. " err=" .. tostring(err))
  end)
  if not ok then
    pcall(function()
      local dp = CS.UnityEngine.Application.persistentDataPath
      CS.System.IO.File.WriteAllText(dp .. "/ya_marker.txt", "FAIL:" .. tostring(err))
    end)
  end
end
