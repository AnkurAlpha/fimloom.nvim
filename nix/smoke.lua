local api
local providers
local transport
local original_health
local original_request
local health_calls = 0
local blocked_requests = 0

local ok, err = xpcall(function()
  local plugin = assert(vim.env.FIMLOOM_PLUGIN, "FIMLOOM_PLUGIN is required")
  vim.opt.runtimepath:prepend(plugin)

  -- -u NONE skips automatic plugin loading.
  dofile(plugin .. "/plugin/fimloom.lua")
  assert(vim.fn.exists(":FIMLoom") == 2, ":FIMLoom was not registered")

  api = require("fimloom")
  assert(
    debug.getinfo(api.setup, "S").source == "@" .. plugin .. "/lua/fimloom/init.lua",
    "FIMLoom was loaded from outside the built package"
  )

  providers = require("fimloom.providers")
  transport = require("fimloom.transport")
  original_health = providers.health
  original_request = transport.request

  -- Setup probes health even with auto_start disabled.
  providers.health = function(_, callback)
    health_calls = health_calls + 1
    callback({ ok = true, ready = true })
    return { cancel = function() return false end }
  end
  transport.request = function()
    blocked_requests = blocked_requests + 1
    error("unexpected transport request in smoke test")
  end

  api.setup({
    provider = "ollama",
    model = "smoke-test-dummy",
    completion = { auto_trigger = false, debounce_ms = 321 },
    server = { auto_start = false },
  })

  assert(api.is_configured(), "setup did not configure FIMLoom")
  assert(api.is_enabled(), "FIMLoom is not enabled")
  local config = api.get_config()
  assert(config.provider == "ollama", "provider was not applied")
  assert(config.model == "smoke-test-dummy", "model was not applied")
  assert(config.completion.auto_trigger == false, "auto_trigger was not applied")
  assert(config.completion.debounce_ms == 321, "debounce_ms was not applied")
  assert(config.server.auto_start == false, "auto_start was not applied")
  assert(api.status().server.owned == false, "unexpected server ownership")
  assert(health_calls == 1, "expected one mocked health probe")
  assert(blocked_requests == 0, "unexpected transport request")
end, debug.traceback)

if api and api.is_configured() then
  local cleaned, cleanup_err = pcall(api.disable)
  if not cleaned then
    ok = false
    err = tostring(err or "") .. "\nCleanup failed: " .. tostring(cleanup_err)
  end
end
if providers and original_health then
  providers.health = original_health
end
if transport and original_request then
  transport.request = original_request
end

if not ok then
  io.stderr:write(tostring(err), "\n")
  vim.cmd("cquit 1")
end
print("PASS: installed FIMLoom smoke test")
