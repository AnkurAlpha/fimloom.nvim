local fixture = require("tests.fixtures.http_server")

return function(t)
  local completion = require("fimloom.completion")
  local config = require("fimloom.config")
  local log = require("fimloom.log")
  local render = require("fimloom.render")
  local state = require("fimloom.state")

  t.test("cold Ollama loading survives typing and returns the newest suggestion", function()
    local server = fixture.start(function(request)
      local body = vim.json.decode(request.body)
      if body.prompt == nil then
        return 200, vim.json.encode({ done = true }), 300
      end
      return 200, vim.json.encode({ response = "42", done = true })
    end)
    local previous = vim.api.nvim_get_current_buf()
    local buffer = vim.api.nvim_create_buf(false, false)
    vim.api.nvim_set_current_buf(buffer)
    local window = vim.api.nvim_get_current_win()
    local previous_virtualedit = vim.wo[window].virtualedit
    vim.wo[window].virtualedit = "onemore"

    local ok, error_message = xpcall(function()
      completion.shutdown()
      state._reset()
      local resolved = config.resolve({
        provider = "ollama",
        endpoint = server.url,
        model = "local-coder",
        completion = { debounce_ms = 10, generation = { max_tokens = 32 } },
        keymaps = { accept = false, dismiss = false, manual = false },
      })
      state.configure(resolved)
      completion.setup(resolved)
      vim.api.nvim_buf_set_lines(buffer, 0, -1, false, { "value = " })
      vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
      assert(completion._on_text_changed())
      assert(
        vim.wait(2000, function()
          return #server.requests == 1
        end, 5),
        "model preload did not reach the server"
      )

      vim.api.nvim_buf_set_text(buffer, 0, #"value = ", 0, #"value = ", { "x" })
      vim.api.nvim_win_set_cursor(window, { 1, #"value = x" })
      assert(completion._on_text_changed())
      assert(
        vim.wait(1000, function()
          return not completion.status().debounce_pending
        end, 5),
        "replacement request was not scheduled"
      )
      t.assert_equal(#server.requests, 1)

      assert(vim.wait(3000, render.has_suggestion, 5), "completion was not rendered")
      t.assert_equal(#server.requests, 2)
      t.assert_deep_equal(vim.json.decode(server.requests[1].body), {
        model = "local-coder",
        stream = false,
      })
      local generated = vim.json.decode(server.requests[2].body)
      t.assert_equal(generated.prompt, "value = x")
      t.assert_equal(generated.options.num_predict, 32)
      t.assert_equal(render.get().text, "42")

      -- After an idle unload, the next request must initiate another preload.
      assert(completion.trigger({ manual = true }))
      assert(
        vim.wait(3000, function()
          return #server.requests == 4 and render.has_suggestion()
        end, 5),
        "a later model load and completion did not finish"
      )
      t.assert_equal(vim.json.decode(server.requests[3].body).prompt, nil)
    end, debug.traceback)

    completion.shutdown()
    log.shutdown()
    render.clear()
    server.stop()
    vim.wo[window].virtualedit = previous_virtualedit
    if vim.api.nvim_buf_is_valid(previous) then
      vim.api.nvim_set_current_buf(previous)
    end
    vim.api.nvim_buf_delete(buffer, { force = true })
    state._reset()
    if not ok then
      error(error_message)
    end
  end)
end
