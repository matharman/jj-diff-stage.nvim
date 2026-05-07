vim.api.nvim_create_user_command("JJDiffStage", function(opts)
	require("jj-diff-stage").open(opts.fargs[1], opts.fargs[2])
end, { nargs = "*" })
