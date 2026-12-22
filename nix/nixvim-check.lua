local ok, err = xpcall(function()
  local test = assert(_G.fimloom_test, "test prelude did not run")
  local case = assert(vim.env.FIMLOOM_TEST_CASE)
  if case == "disabled" then
    assert(test.calls == 0, "setup ran while disabled")
    assert(package.loaded.fimloom == nil, "FIMLoom loaded while disabled")
    return
  end

  assert(test.calls == 1, "setup must run once")
  assert(test.probes == 1, "expected one mocked health probe")
  assert(vim.fn.exepath("curl") == vim.env.FIMLOOM_EXPECTED_CURL, "curl missing from PATH")
  local api = require("fimloom")
  assert(api.is_configured(), "FIMLoom was not configured")
  local config = api.get_config()
  assert(config.server.auto_start == false, "auto_start must be false")
  assert(api.status().server.error_kind == "unavailable", "unexpected server start")
  assert(api.status().server.owned == false, "unexpected server ownership")
  if case == "settings" then
    assert(test.settings.server.auto_start == false, "false was not serialized")
    assert(config.completion.debounce_ms == 321, "debounce was not applied")
    assert(vim.deep_equal(config.completion.context.filetypes.allow, { "lua", "nix" }),
      "list setting was not applied")
  end
end, debug.traceback)

if not ok then
  io.stderr:write(tostring(err), "\n")
  vim.cmd("cquit 1")
end
print("PASS: FIMLoom Nixvim " .. vim.env.FIMLOOM_TEST_CASE)
