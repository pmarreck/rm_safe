-- The build injects unmodified Lua declarations, option parser and operand
-- loop from bin/rm-safe. All I/O below goes to one private memory volume.
local volume, pending
local fs = { currentdir = function() return volume.cwd end }
-- @COMMON

local function write(...)
    volume:write(table.concat({...}))
end

local function run_picker(_, menu)
    local options = {}
    for i,line in ipairs(menu) do
        write(line:match("^(.-)" .. PICKER_DELIM .. "%d+$"), "\n")
        options[i] = tostring(i)
        volume:choice(options[i])
    end
    write("Choose a move by number, or type cancel.")
    return coroutine.yield()
end

local function prompt_yes_no(prompt)
    write(prompt)
    volume:choice("y")
    volume:choice("n")
    local yes = coroutine.yield() == "y"
    if not yes then write("Kept ", prompt:match("'(.*)'") or "item", "\n") end
    return yes
end

local function cli(arg, run_tests)
    local function exit_with(code) error(code,0) end
    local function get_trash_base() return "/demo/Trash" end
    local function count_log_fragments() return volume.length end
    local function each_log_line()
        local i = -1
        return function()
            i = i + 1
            if i < volume.length then return volume:line(i) end
        end
    end
    local function fragment_path_for(path) return volume:fragment(path) end
    local function write_exclusive(path, text, mode)
        if volume:create(path, text, mode == FRAGMENT_MODE) then return true end
        return false,17
    end
    local function rename_noreplace(src,dst) return volume:rename(src,dst) end
    local function path_exists(path) return volume:exists(resolve_path(path)) end
    local function is_directory_nonlink(path) return volume:directory(resolve_path(path)) end
    local function remove(path) volume:remove(path) end
    local function date(fmt)
        local stamp = volume:date()
        if fmt == "!%Y%m%d%H%M%S" then return (stamp:gsub("%D","")) end
        return stamp .. (fmt:sub(-1) == "Z" and "Z" or "")
    end

    -- No host permissions, subprocesses, mount points or retention jobs.
    local function yes() return true end
    local function no() return false end
    local os = {date=date, remove=remove, getenv=function() return nil end}
    local io, stderr_write = {write=write}, write
    local ffi = {C={getpid=function() return 42 end, unlink=remove}}
    local function print(msg) write(msg,"\n") end
    local TRASH_BASE_DIR, TRASH_FILES_DIR, TRASH_INFO_DIR, LOG_DIR = "", "", "", ""
    local OS, USER_NAME, HAS_GUM, TRASHED_ITEMS, EEXIST = "Linux", "demo", true, {}, 17
    local is_interactive_terminal, mount_check = yes, yes
    local detect_capabilities, maybe_start_retention, delete_zone = no, no, no
    local is_immutable, is_protected, real_dir = no, no, resolve_path
    local file_exists, mkdir_p = path_exists, is_directory_nonlink
    -- @CLI
end

local function command(args)
    local argv = {}
    for i = 1,args.length do argv[i] = args[i-1] end
    local ok, code = pcall(cli,argv,function() return volume:checks() end)
    if ok or type(code) ~= "number" then error(tostring(code)) end
    return code
end

-- A suspended invocation resumes exactly where its native prompt read.
return function(host, input)
    volume = host
    if not pending then pending = coroutine.create(command) end
    local ok, result = coroutine.resume(pending,input)
    if not ok then error(result) end
    if coroutine.status(pending) == "dead" then
        pending = nil
        return result
    end
    return -1
end
