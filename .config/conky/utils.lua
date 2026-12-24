function conky_workspace()
  ---@type string[]
  local w = {
    "⚫ ",
    "⚫ ",
    "⚫ ",
    "⚫",
  }

  local desktop = tonumber(conky_parse "$desktop")
  if desktop ~= nil and desktop >= 1 and desktop <= 4 then
    w[desktop] = "${color1}" .. w[desktop] .. "${color}"
  end

  return conky_parse("$font2$alignr" .. table.concat(w) .. "$font")
end

-- Detect the "stuck at ~600 MHz" CPU state.
--
-- Each call (rate limited to every 2 s) samples the highest current frequency
-- across all cores and keeps a sliding window of samples. If no sample in the
-- window reaches the threshold, the CPU is considered stuck: a warning line is
-- returned, and a single dunst notification is sent (and closed on recovery).
--
-- Use with ${lua_parse cpufreq_status}. Returns "" when OK, otherwise a string
-- starting with a newline, so that it can be appended to an existing line.
---@class CpufreqState
---@field threshold integer MHz
---@field window integer seconds
---@field interval integer seconds between samples
---@field samples { t: integer, mhz: integer }[]
---@field last integer time of last sample
---@field output string last returned conky text
---@field notify_id string? dunst notification id while in bad state

---@type CpufreqState
local cpufreq = {
  threshold = 800, -- MHz
  window = 10, -- seconds
  interval = 2, -- seconds between samples
  samples = {},
  last = 0,
  output = "",
  notify_id = nil,
}

local function read_max_mhz()
  ---@type number
  local max = 0
  local i = 0
  while true do
    local f =
      io.open("/sys/devices/system/cpu/cpu" .. i .. "/cpufreq/scaling_cur_freq")
    if not f then
      break
    end
    local khz = tonumber((f:read "*l")) or 0
    f:close()
    if khz > max then
      max = khz
    end
    i = i + 1
  end
  return math.floor(max / 1000)
end

function conky_cpufreq_status()
  local s = cpufreq
  local now = os.time()
  if now - s.last < s.interval then
    return s.output
  end
  s.last = now

  table.insert(s.samples, { t = now, mhz = read_max_mhz() })
  local first = s.samples[1]
  while first and first.t < now - s.window do
    table.remove(s.samples, 1)
    first = s.samples[1]
  end
  local oldest = first and first.t or now

  local peak = 0
  for _, sample in ipairs(s.samples) do
    if sample.mhz > peak then
      peak = sample.mhz
    end
  end

  local covered = now - oldest >= s.window * 3 / 4
  if covered and peak < s.threshold then
    s.output = "\n${color red}${font1}CPU stuck at "
      .. peak
      .. " MHz!$font$alignr${color red}replug power$color"
    if not s.notify_id then
      local p = io.popen(
        "notify-send -p -u critical -a cpufreq 'CPU frequency stuck' "
          .. string.format(
            "'Max frequency has stayed below %d MHz for %ds (peak %d MHz). "
              .. "Try replugging the power cable.'",
            s.threshold,
            s.window,
            peak
          )
          .. " 2>/dev/null"
      )
      s.notify_id = p:read "*l" or ""
      p:close()
    end
  else
    s.output = ""
    if s.notify_id then
      if s.notify_id ~= "" then
        os.execute("dunstify -C " .. s.notify_id .. " >/dev/null 2>&1 &")
      end
      s.notify_id = nil
    end
  end

  return s.output
end
