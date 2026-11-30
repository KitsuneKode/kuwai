local list = io.popen("find hypr -name '*.lua' | sort")
local files = {}
for path in list:lines() do
    files[#files + 1] = path
end
list:close()
assert(#files > 10, 'the config is found')

local used = {
    '=%s*os%.execute%s*%(',
    'if%s+os%.execute%s*%(',
    'if%s+not%s+os%.execute%s*%(',
    'return%s+os%.execute%s*%(',
    'and%s+os%.execute%s*%(',
    'or%s+os%.execute%s*%(',
    'os%.execute%s*%b()%s*[=~]=',
}
local bad = {}
for _, path in ipairs(files) do
    local f = assert(io.open(path))
    local n = 0
    for line in f:lines() do
        n = n + 1
        local code = line:gsub('%-%-.*$', '')
        for _, pat in ipairs(used) do
            if code:find(pat) then
                bad[#bad + 1] = path .. ':' .. n .. ': ' .. line:gsub('^%s+', '')
                break
            end
        end
    end
    f:close()
end
assert(#bad == 0, 'Hyprland reaps its own children, so os.execute never has a status there (nil, "No child processes"): read a word from io.popen instead\n' .. table.concat(bad, '\n'))
print('test_execute_status: ok')
