return function(t)
  local completion = require("fimloom.completion")
  local config = require("fimloom.config")
  local log = require("fimloom.log")
  local render = require("fimloom.render")
  local state = require("fimloom.state")

  local function fake_provider()
    local fake = {
      calls = {},
      preloads = {},
    }

    function fake.preload(_, callback)
      local handle = { cancelled = false }
      function handle:cancel()
        self.cancelled = true
        return true
      end
      fake.preloads[#fake.preloads + 1] = { callback = callback, handle = handle }
      return handle
    end

    function fake.complete(captured, _, callback)
      local handle = {
        cancelled = false,
      }

      function handle:cancel()
        self.cancelled = true
        return true
      end

      fake.calls[#fake.calls + 1] = {
        context = captured,
        callback = callback,
        handle = handle,
      }
      return handle
    end

    return fake
  end

  local function with_runtime(options, lines, callback)
    completion.shutdown()
    log.shutdown()
    render.clear()
    state._reset()

    local previous = vim.api.nvim_get_current_buf()
    local buffer = vim.api.nvim_create_buf(false, false)
    vim.api.nvim_set_current_buf(buffer)
    vim.api.nvim_buf_set_lines(buffer, 0, -1, false, lines)
    local window = vim.api.nvim_get_current_win()
    local previous_virtualedit = vim.wo[window].virtualedit
    vim.wo[window].virtualedit = "onemore"
    local resolved = config.resolve(vim.tbl_deep_extend("force", {
      provider = "llamacpp",
      keymaps = {
        accept = false,
        dismiss = false,
        manual = false,
      },
    }, options or {}))
    local fake = fake_provider()
    state.configure(resolved)
    completion.setup(resolved, { providers = fake })

    local ok, error_message = xpcall(function()
      callback(buffer, window, fake, resolved)
    end, debug.traceback)

    completion.shutdown()
    log.shutdown()
    render.clear()
    vim.wo[window].virtualedit = previous_virtualedit
    if vim.api.nvim_buf_is_valid(previous) then
      vim.api.nvim_set_current_buf(previous)
    end
    vim.api.nvim_buf_delete(buffer, { force = true })
    state._reset()

    if not ok then
      error(error_message)
    end
  end

  local function wait_for(predicate, message)
    local completed = vim.wait(1000, predicate, 5)
    assert(completed, message or "scheduled completion work did not finish")
  end

  t.test("Ollama model load survives typing and completes the newest context", function()
    with_runtime({
      provider = "ollama",
      model = "local-coder",
      completion = { debounce_ms = 10 },
    }, { "value = " }, function(buffer, window, fake)
      vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
      assert(completion.trigger({ manual = true }))
      t.assert_equal(#fake.preloads, 1)
      t.assert_equal(#fake.calls, 0)

      vim.api.nvim_buf_set_text(buffer, 0, #"value = ", 0, #"value = ", { "x" })
      vim.api.nvim_win_set_cursor(window, { 1, #"value = x" })
      assert(completion._on_text_changed())
      wait_for(function()
        return not completion.status().debounce_pending
      end)
      t.assert_equal(#fake.preloads, 1)
      t.assert_equal(fake.preloads[1].handle.cancelled, false)
      t.assert_equal(#fake.calls, 0)

      fake.preloads[1].callback({ ok = true })
      wait_for(function()
        return #fake.calls == 1
      end)
      t.assert_equal(fake.calls[1].context.prefix, "value = x")
      fake.calls[1].callback({ ok = true, text = " + 1" })
      wait_for(render.has_suggestion)
      t.assert_equal(render.get().text, " + 1")
    end)
  end)

  t.test("disabling completion cancels a pending Ollama model load", function()
    with_runtime(
      { provider = "ollama", model = "local-coder" },
      { "value = " },
      function(_, window, fake)
        vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
        assert(completion.trigger({ manual = true }))
        completion.shutdown()
        t.assert_equal(fake.preloads[1].handle.cancelled, true)
        fake.preloads[1].callback({ ok = true })
        vim.wait(30, function()
          return false
        end, 5)
        t.assert_equal(#fake.calls, 0)
      end
    )
  end)

  t.test("cursor movement while Ollama loads never sends stale editor context", function()
    with_runtime(
      { provider = "ollama", model = "local-coder" },
      { "value = " },
      function(_, window, fake)
        vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
        assert(completion.trigger({ manual = true }))
        vim.api.nvim_win_set_cursor(window, { 1, 0 })
        completion._on_cursor_moved()
        t.assert_equal(completion.status().active_request_id, nil)
        t.assert_equal(fake.preloads[1].handle.cancelled, false)
        fake.preloads[1].callback({ ok = true })
        vim.wait(30, function()
          return false
        end, 5)
        t.assert_equal(#fake.calls, 0)
      end
    )
  end)

  t.test("failed Ollama model loading can be retried", function()
    with_runtime(
      { provider = "ollama", model = "local-coder" },
      { "value = " },
      function(_, window, fake)
        vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
        assert(completion.trigger())
        fake.preloads[1].callback({ ok = false, error = { kind = "http", message = "unavailable" } })
        wait_for(function()
          return completion.status().active_request_id == nil
        end)
        t.assert_equal(#fake.calls, 0)
        assert(completion.trigger())
        t.assert_equal(#fake.preloads, 2)
      end
    )
  end)

  t.test("manual completion renders and accepts provider text", function()
    with_runtime({}, { "local answer = " }, function(buffer, window, fake)
      vim.api.nvim_win_set_cursor(window, { 1, #"local answer = " })

      t.assert_equal(completion.trigger({ manual = true }), true)
      t.assert_equal(#fake.calls, 1)
      fake.calls[1].callback({ ok = true, text = "42\n\n  \n" })
      wait_for(render.has_suggestion)

      t.assert_equal(render.get().text, "42")
      t.assert_equal(completion.accept(), true)
      t.assert_equal(vim.api.nvim_buf_get_lines(buffer, 0, -1, false)[1], "local answer = 42")
    end)
  end)

  t.test("new completion requests cancel and supersede older work", function()
    with_runtime({}, { "value = " }, function(_, window, fake)
      vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
      assert(completion.trigger({ manual = true }))
      assert(completion.trigger({ manual = true }))

      t.assert_equal(#fake.calls, 2)
      t.assert_equal(fake.calls[1].handle.cancelled, true)
      fake.calls[1].callback({ ok = true, text = "old" })
      fake.calls[2].callback({ ok = true, text = "new" })
      wait_for(render.has_suggestion)

      t.assert_equal(render.get().text, "new")
    end)
  end)

  t.test("stale responses never render after the buffer changes", function()
    with_runtime({}, { "value = " }, function(buffer, window, fake)
      vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
      assert(completion.trigger({ manual = true }))
      vim.api.nvim_buf_set_text(buffer, 0, 0, 0, 0, { "local " })
      fake.calls[1].callback({ ok = true, text = "1" })
      vim.wait(50, function()
        return false
      end, 5)

      t.assert_equal(render.has_suggestion(), false)
      t.assert_equal(completion.status().active_request_id, nil)
    end)
  end)

  t.test("automatic completion is debounced without blocking text changes", function()
    with_runtime({
      completion = {
        debounce_ms = 25,
      },
    }, { "value = " }, function(_, window, fake)
      vim.api.nvim_win_set_cursor(window, { 1, #"value = " })

      t.assert_equal(completion._on_text_changed(), true)
      t.assert_equal(#fake.calls, 0)
      t.assert_equal(completion.status().debounce_pending, true)
      wait_for(function()
        return #fake.calls == 1
      end, "debounced provider request was not started")
      t.assert_equal(completion.status().debounce_pending, false)
    end)
  end)

  t.test("typing cancels an active request before scheduling its replacement", function()
    with_runtime({
      completion = {
        debounce_ms = 20,
      },
    }, { "value = " }, function(_, window, fake)
      vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
      assert(completion.trigger({ manual = true }))
      local first = fake.calls[1]

      assert(completion._on_text_changed())
      t.assert_equal(first.handle.cancelled, true)
      t.assert_equal(#fake.calls, 1)
      wait_for(function()
        return #fake.calls == 2
      end)
    end)
  end)

  t.test("matching prefix typing keeps the remaining suggestion without a new request", function()
    with_runtime({
      completion = {
        debounce_ms = 10,
      },
    }, { "" }, function(buffer, window, fake)
      vim.api.nvim_win_set_cursor(window, { 1, 0 })
      assert(completion.trigger({ manual = true }))
      fake.calls[1].callback({ ok = true, text = 'print("Hello")' })
      wait_for(render.has_suggestion)

      vim.api.nvim_buf_set_text(buffer, 0, 0, 0, 0, { "pri" })
      vim.api.nvim_win_set_cursor(window, { 1, 3 })
      t.assert_equal(completion._on_text_changed(), true)
      t.assert_equal(render.get().text, 'nt("Hello")')
      vim.wait(30, function()
        return false
      end, 5)
      t.assert_equal(#fake.calls, 1)
      t.assert_equal(completion.status().debounce_pending, false)
    end)
  end)

  t.test("matching then mismatching text clears and automatically requests replacement", function()
    with_runtime({
      completion = {
        debounce_ms = 10,
      },
    }, { "" }, function(buffer, window, fake)
      assert(completion.trigger({ manual = true }))
      fake.calls[1].callback({ ok = true, text = "print" })
      wait_for(render.has_suggestion)

      vim.api.nvim_buf_set_text(buffer, 0, 0, 0, 0, { "pri" })
      vim.api.nvim_win_set_cursor(window, { 1, 3 })
      assert(completion._on_text_changed())
      t.assert_equal(render.get().text, "nt")

      vim.api.nvim_buf_set_text(buffer, 0, 3, 0, 3, { "x" })
      vim.api.nvim_win_set_cursor(window, { 1, 4 })
      assert(completion._on_text_changed())
      t.assert_equal(render.has_suggestion(), false)
      wait_for(function()
        return #fake.calls == 2
      end, "divergence did not start a replacement request")
    end)
  end)

  t.test("typing the full suggestion manually clears it without duplicate acceptance", function()
    with_runtime({}, { "value = " }, function(buffer, window, fake)
      local column = #"value = "
      vim.api.nvim_win_set_cursor(window, { 1, column })
      assert(completion.trigger({ manual = true }))
      fake.calls[1].callback({ ok = true, text = "42" })
      wait_for(render.has_suggestion)

      vim.api.nvim_buf_set_text(buffer, 0, column, 0, column, { "42" })
      vim.api.nvim_win_set_cursor(window, { 1, #"value = 42" })
      assert(completion._on_text_changed())
      t.assert_equal(render.has_suggestion(), false)
      t.assert_equal(completion.accept(), false)
      t.assert_equal(vim.api.nvim_buf_get_lines(buffer, 0, -1, false)[1], "value = 42")
    end)
  end)

  t.test("cursor-first event ordering consumes once and suppresses duplicate work", function()
    with_runtime({}, { "" }, function(buffer, window, fake)
      assert(completion.trigger({ manual = true }))
      fake.calls[1].callback({ ok = true, text = "hello" })
      wait_for(render.has_suggestion)

      vim.api.nvim_buf_set_text(buffer, 0, 0, 0, 0, { "he" })
      vim.api.nvim_win_set_cursor(window, { 1, 2 })
      completion._on_cursor_moved()
      t.assert_equal(render.get().text, "llo")
      t.assert_equal(completion._on_text_changed(), true)
      t.assert_equal(render.get().text, "llo")
      t.assert_equal(#fake.calls, 1)
    end)
  end)

  t.test("prefix preservation can be disabled", function()
    with_runtime({
      completion = {
        auto_trigger = false,
        preserve_matching_prefix = false,
      },
    }, { "" }, function(buffer, window, fake)
      assert(completion.trigger({ manual = true }))
      fake.calls[1].callback({ ok = true, text = "hello" })
      wait_for(render.has_suggestion)

      vim.api.nvim_buf_set_text(buffer, 0, 0, 0, 0, { "h" })
      vim.api.nvim_win_set_cursor(window, { 1, 1 })
      t.assert_equal(completion._on_text_changed(), false)
      t.assert_equal(render.has_suggestion(), false)
      t.assert_equal(#fake.calls, 1)
    end)
  end)

  t.test("InsertLeave and BufLeave clear suggestions and pending requests", function()
    with_runtime({}, { "value = " }, function(_, window, fake)
      vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
      assert(completion.trigger({ manual = true }))
      vim.api.nvim_exec_autocmds("InsertLeave", {})
      t.assert_equal(fake.calls[1].handle.cancelled, true)
      t.assert_equal(completion.status().active_request_id, nil)

      assert(completion.trigger({ manual = true }))
      fake.calls[2].callback({ ok = true, text = "42" })
      wait_for(render.has_suggestion)
      vim.api.nvim_exec_autocmds("BufLeave", {})
      t.assert_equal(render.has_suggestion(), false)
    end)
  end)

  t.test("completion cleanup normalizes fences and removes suffix overlap", function()
    t.assert_equal(completion.sanitize("```lua\r\nvalue\r\nend\r\n```", ""), "value\nend")
    t.assert_equal(completion.sanitize("valueend", "end\nnext"), "value")
    t.assert_equal(completion.sanitize("a + b; end", "\nend\n\nprint()"), "a + b;")
    t.assert_equal(completion.sanitize("value }", "\n}\nnext"), "value")
    t.assert_equal(completion.sanitize("value", "\nexample"), "value")
    t.assert_equal(completion.sanitize("weekend", "\nend"), "weekend")
    t.assert_equal(completion.sanitize("end", "end\nnext"), nil)
    t.assert_equal(completion.sanitize("  \n", ""), nil)
    t.assert_equal(completion.sanitize("value\n\n  \n", ""), "value")
    t.assert_equal(
      completion.sanitize("one\ntwo\nthree", "", {
        max_bytes = 100,
        max_lines = 2,
      }),
      "one\ntwo"
    )
    t.assert_equal(
      completion.sanitize("αβγ", "", {
        max_bytes = 5,
        max_lines = 10,
      }),
      "αβ"
    )
  end)

  t.test("dismissal cancels pending work and is idempotent", function()
    with_runtime({}, { "value = " }, function(_, window, fake)
      vim.api.nvim_win_set_cursor(window, { 1, #"value = " })
      assert(completion.trigger({ manual = true }))

      t.assert_equal(completion.dismiss(), true)
      t.assert_equal(fake.calls[1].handle.cancelled, true)
      t.assert_equal(completion.dismiss(), false)
      t.assert_equal(completion.status().active_request_id, nil)
    end)
  end)

  t.test("setup preserves existing non-accept insert-mode mappings", function()
    completion.shutdown()
    state._reset()
    vim.keymap.set("i", "<C-]>", "existing-dismiss-map", {
      desc = "Existing dismiss mapping",
    })

    local ok, error_message = xpcall(function()
      local resolved = config.resolve({
        provider = "llamacpp",
        keymaps = {
          accept = false,
          dismiss = "<C-]>",
          manual = false,
        },
      })
      state.configure(resolved)
      completion.setup(resolved, { providers = fake_provider() })
      local existing = vim.fn.maparg("<C-]>", "i", false, true)

      t.assert_equal(existing.desc, "Existing dismiss mapping")
      t.assert_equal(existing.rhs, "existing-dismiss-map")
    end, debug.traceback)

    completion.shutdown()
    pcall(vim.keymap.del, "i", "<C-]>")
    state._reset()

    if not ok then
      error(error_message)
    end
  end)

  t.test("Codeium-style Tab claims the key and schedules safe acceptance", function()
    completion.shutdown()
    state._reset()

    vim.keymap.set("i", "<Tab>", "existing-tab-map", {
      desc = "Existing tab mapping",
    })

    local ok, error_message = xpcall(function()
      with_runtime({
        keymaps = {
          accept = "<Tab>",
        },
      }, { "local answer = " }, function(buffer, window, fake)
        local installed = vim.fn.maparg("<Tab>", "i", false, true)
        t.assert_equal(installed.desc, "FIMLoom: accept inline suggestion")
        t.assert_equal(installed.expr, 1)
        t.assert_equal(installed.nowait, 1)

        vim.api.nvim_win_set_cursor(window, { 1, #"local answer = " })
        t.assert_equal(completion.trigger({ manual = true }), true)
        fake.calls[1].callback({ ok = true, text = "42" })
        wait_for(render.has_suggestion)

        t.assert_equal(installed.callback(), "")
        t.assert_equal(vim.api.nvim_buf_get_lines(buffer, 0, -1, false)[1], "local answer = ")
        wait_for(function()
          return vim.api.nvim_buf_get_lines(buffer, 0, -1, false)[1] == "local answer = 42"
        end, "scheduled Tab acceptance did not edit the buffer")

        local live = vim.fn.maparg("<Tab>", "i", false, true)
        t.assert_equal(live.callback(), vim.api.nvim_replace_termcodes("<Tab>", true, false, true))
      end)

      local removed = vim.fn.maparg("<Tab>", "i", false, true)
      t.assert_equal(vim.tbl_isempty(removed), true)
    end, debug.traceback)

    completion.shutdown()
    pcall(vim.keymap.del, "i", "<Tab>")
    state._reset()

    if not ok then
      error(error_message)
    end
  end)
end
