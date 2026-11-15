local M = {}
local config = require("illustrate.config")
local utils = require("illustrate.utils")
utils.setup_notify()

function M.setup(options)
    config.setup(options)
end

local function create_documenmt(filename, type)
    local template_files = config.options.template_files
    local template_path = nil

    if type == "svg" then
        template_path = template_files.directory.svg .. template_files.default.svg
    elseif type == "ai" then
        template_path = template_files.directory.ai .. template_files.default.ai
    else
        vim.notify("[illustrate.nvim] Unrecognised file type.", vim.log.levels.ERROR)
        return
    end

    return utils.create_document(filename, template_path)
end

local function create_and_open(new_file_name, caption, label, type)
    new_file_name = new_file_name .. '.' .. type
    local new_document_path = create_documenmt(new_file_name, type)
    local relative_path = utils.get_relative_path(new_document_path)
    utils.insert_include_code(relative_path, caption, label)
    utils.open_file_in_vector_program(new_document_path)
    return true
end

local function extract_path_from_figure()
    local file_path = nil
    local filetype = vim.bo.filetype

    if filetype == "tex" then
        file_path = utils.extract_path_from_tex_figure_environment()
    elseif filetype == "markdown" then
        local line = vim.fn.getline(".")
        file_path = line:match("!%[[^%]]*%]%((.-)%s*%)")
    elseif filetype == "typst" then
        file_path = utils.extract_path_from_typst_figure_environment()
    else
        vim.notify("[illustrate.nvim] Not a tex, markdown or typst, document.", vim.log.levels.INFO)
        return
    end

    return file_path
end

-- Asks (optionally) for caption and label, then calls `on_done(caption, label)`.
-- A cancelled prompt leaves the value nil, so the template placeholder is used.
local function read_optionally_caption_and_label(caption, label, filetype, on_done)
    local function ask_label()
        local is_latex_or_typst_document = filetype == 'tex' or filetype == 'typst'
        if label == nil and config.options.prompt_label and is_latex_or_typst_document then
            utils.input("Provide label for the figure: ", nil, function(input)
                on_done(caption, input)
            end)
        else
            on_done(caption, label)
        end
    end

    if caption == nil and config.options.prompt_caption then
        utils.input("Provide caption for the figure: ", nil, function(input)
            caption = input
            ask_label()
        end)
    else
        ask_label()
    end
end

function M.open_under_cursor()
    local file_path = extract_path_from_figure()

    if file_path then
        local filename = string.match(file_path, "([^/]+)$")
        local illustration_dir = utils.get_path_to_illustration_dir()

        if illustration_dir == nil then
            vim.notify("[illustrate.nvim] You attempt to open a figure but the illustration directory cannot be found.", vim.log.levels.ERROR)
            return
        end

        file_path = illustration_dir .. '/' .. filename

        -- Check existence up front: some apps (e.g. Inkscape) are launched in
        -- the background with output discarded, so a failed open can't be
        -- detected from the command's result.
        local file_exists = vim.fn.filereadable(file_path) == 1
        local open_was_successful = file_exists and utils.open_file_in_vector_program(file_path)

        if not open_was_successful then
            local illustration_filetype = nil
            if file_path:match("%.ai$") then
                illustration_filetype = 'ai'
            elseif file_path:match("%.svg$") then
                illustration_filetype = 'svg'
            else
                vim.notify("[illustrate.nvim] file type unknown.", vim.log.levels.ERROR)
                return
            end

            local win = vim.api.nvim_get_current_win()
            utils.input("File does not exist. Create now? ", filename, function(new_filename)
                if not new_filename or new_filename == '' then
                    return
                end
                utils.in_window(win, function()
                    local new_document_path = create_documenmt(new_filename, illustration_filetype)
                    utils.open_file_in_vector_program(new_document_path)
                end)
            end)
        end
    else
        vim.notify("[illustrate.nvim] No figure environment found under cursor", vim.log.levels.INFO)
    end
end

local function validate_file_name(new_file_name)
    if new_file_name == nil or new_file_name == '' then
        vim.notify("[illustrate.nvim] Figure name can't be empty.", vim.log.levels.ERROR)
        return false
    end

    if new_file_name:match("%.ai$") or new_file_name:match("%.svg$") then
        vim.notify("[illustrate.nvim] The file name should not contain the file type (.ai/.svg).", vim.log.levels.ERROR)
        return false
    end

    return true
end

-- Prompts are asynchronous when vim.ui.input is overridden (e.g. snacks.nvim,
-- dressing.nvim). In that case this returns nil and the work completes in the
-- callbacks. With the built-in vim.ui.input (or when all values are passed in)
-- everything runs synchronously and the success boolean is returned.
local function prompt_create_and_open(new_file_name, caption, label, type)
    local win = vim.api.nvim_get_current_win()
    local filetype = vim.bo.filetype
    local result = nil

    local function with_file_name(name)
        if not validate_file_name(name) then
            result = false
            return
        end

        read_optionally_caption_and_label(caption, label, filetype, function(final_caption, final_label)
            result = utils.in_window(win, function()
                return create_and_open(name, final_caption, final_label, type)
            end)
        end)
    end

    if new_file_name == nil then
        utils.input("[" .. type:upper() .. "] Filename (w/o extension): ", nil, function(input)
            if input == nil then
                result = false -- cancelled
                return
            end
            with_file_name(input)
        end)
    else
        with_file_name(new_file_name)
    end

    return result
end

function M.create_and_open_svg(new_file_name, caption, label)
    return prompt_create_and_open(new_file_name, caption, label, 'svg')
end

function M.create_and_open_ai(new_file_name, caption, label)
    return prompt_create_and_open(new_file_name, caption, label, 'ai')
end

return M
