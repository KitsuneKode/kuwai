package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local function stub()
	return setmetatable({}, {
		__index = function(t, k)
			local v = stub()
			rawset(t, k, v)
			return v
		end,
		__call = function()
			return stub()
		end,
	})
end

local bound = {}
_G.hl = stub()
rawset(hl, 'bind', function(keys, _, opts)
	bound[#bound + 1] = { keys = keys, what = (opts or {}).description }
	return { remove = function() end }
end)
for name, answer in pairs({ get_config = false, get_monitors = {}, timer = false, exec_cmd = false, dispatch = false, on = false }) do
	rawset(hl, name, function() return answer or nil end)
end

local dir = os.tmpname()
os.remove(dir)
assert(os.execute('mkdir -p ' .. dir .. '/scripts ' .. dir .. '/state'))
for _, f in ipairs({ 'voxtype-toggle.sh', 'voxtype-cancel.sh', 'shuush_do.py', 'voxtype-studio.py' }) do
	assert(io.open(dir .. '/scripts/' .. f, 'w')):close()
end

local K = require('kuwai.core')
K.config_home, K.state_home, K.state_dir, K.state = dir, dir, dir .. '/state', {}
K.bin = 'bin'
K.counts_path = dir .. '/state/bind-counts.tsv'
K.voxtype_scripts = dir .. '/scripts/'
K.has = function() return true end
local get = K.get
K.get = function(name) return name == 'input.kb_layout' and 'us,de' or get(name) end
for _, part in ipairs({ 'features', 'binds', 'extras', 'automation', 'voxtype' }) do
	assert(K.load('kuwai.' .. part), part .. '.lua loads: ' .. table.concat(K.errors, '; '))
end
os.execute('rm -rf ' .. dir)

local NAMES = {
	['['] = 'bracketleft', [']'] = 'bracketright', ['/'] = 'slash', [','] = 'comma', ['.'] = 'period', ['`'] = 'grave',
	['='] = 'equal', ['-'] = 'minus', enter = 'return', esc = 'escape', ['left click'] = 'mouse:272', ['right click'] = 'mouse:273', ['middle click'] = 'mouse:274',
	['←'] = 'left', ['→'] = 'right', ['↑'] = 'up', ['↓'] = 'down',
}
local MODS = { super = true, ctrl = true, alt = true, shift = true }

local function chords(cell)
	local out, last = {}, nil
	cell = cell:gsub('\\`', '\1'):gsub('%b()', '')
	for code in cell:gmatch('`([^`]+)`') do
		local parts = {}
		for part in code:gsub('\1', '`'):gmatch('[^+]+') do
			local name = part:lower()
			parts[#parts + 1] = NAMES[name] or name
		end
		if last and not MODS[parts[1]] and not parts[1]:find('^xf86') and #parts == 1 then
			local whole = {}
			for i = 1, #last - 1 do
				whole[i] = last[i]
			end
			local family = last[1]:match('^xf86audio') or last[1]:match('^xf86monbrightness')
			whole[#whole + 1] = (family or '') .. parts[1]
			parts = whole
		end
		last = parts
		out[#out + 1] = parts
	end
	return out
end

local live = {}
for _, b in ipairs(bound) do
	live[K.chord(b.keys)] = b.what or true
end

local EACH = {
	arrows = { 'left', 'right', 'up', 'down' },
	scroll = { 'mouse_up', 'mouse_down' },
	['1…0'] = { '1', '2', '3', '4', '5', '6', '7', '8', '9', '0' },
}
local listed, wrong = {}, {}
local function check(parts, where)
	local key = parts[#parts]
	for _, one in ipairs(EACH[key] or { key }) do
		parts[#parts] = one
		local chord = K.chord(table.concat(parts, ' + '))
		listed[chord] = true
		if not live[chord] then
			wrong[#wrong + 1] = where .. ': ' .. table.concat(parts, '+')
		end
	end
end

for line in io.lines('docs/manual/keybindings.md') do
	if line:find('^## Inside panels') then
		break
	end
	local cell = line:match('^| (`.-) | ') or line:match('^| (Repeat.-) | ')
	if cell and not cell:find('^Repeat') then
		for _, parts in ipairs(chords(cell)) do
			check(parts, 'keybindings.md')
		end
	end
end

for _, page in ipairs({ 'first-ten-minutes', 'agents', 'second-monitor', 'something-broke', 'update-or-go-back', 'uninstall', 'install' }) do
	for line in io.lines('docs/manual/' .. page .. '.md') do
		for code in line:gmatch('`(Super%+[^`]+)`') do
			check(chords('`' .. code .. '`')[1], page .. '.md')
		end
	end
end
assert(#wrong == 0, 'the manual lists shortcuts kuwai does not bind:\n  ' .. table.concat(wrong, '\n  '))

local missing = {}
for _, b in ipairs(bound) do
	if b.what and not listed[K.chord(b.keys)] then
		missing[#missing + 1] = b.keys .. '  ' .. b.what
	end
end
assert(#missing == 0, 'docs/manual/keybindings.md leaves out:\n  ' .. table.concat(missing, '\n  '))
print('ok manual keys')
