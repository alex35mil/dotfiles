NVLTOML = {
    {
        "neovim/nvim-lspconfig",
        opts = {
            tools = {
                tombi = {
                    lsp = {
                        settings = {
                            tombi = {
                                ["toml-version"] = "v1.1.0",
                            },
                        },
                    },
                },
            },
        },
    },

    {
        "nvim-treesitter/nvim-treesitter",
        opts = {
            ensure_installed = {
                "toml",
            },
        },
    },
}

return NVLTOML
