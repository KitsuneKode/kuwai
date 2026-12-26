local M = {}

local function toward_zero(n)
	return n >= 0 and math.floor(n) or -math.floor(-n)
end

local function dy(e)
	return e and e.delta and tonumber(e.delta.y) or 0
end

local function ms(e)
	return e and tonumber(e.time_ms) or 0
end

function M.slider(o)
	local travel, sent, last, live = 0, 0, nil, false
	local function flush(now)
		local due = toward_zero(-travel / o.px) - sent
		if due == 0 then
			return
		end
		sent, last = sent + due, now
		o.send(due)
	end
	return {
		start = function()
			travel, sent, last = 0, 0, nil
			live = not o.allowed or o.allowed() == true
			if live and o.on_start then
				o.on_start()
			end
		end,
		update = function(e)
			if not live then
				return
			end
			travel = travel + dy(e)
			local now = ms(e)
			if not last or now - last >= o.gap or now < last then
				flush(now)
			end
		end,
		finish = function(e)
			if not live then
				return
			end
			live = false
			if not (e and e.cancelled) then
				flush(ms(e))
			end
		end,
	}
end

function M.pull(o)
	local travel, speed, last, live = 0, 0, nil, false
	return {
		start = function()
			travel, speed, last, live = 0, 0, nil, o.allowed()
			if live and o.on_start then
				o.on_start()
			end
		end,
		update = function(e)
			if not live then
				return
			end
			local d, now = -dy(e) / o.span, ms(e)
			travel = travel + d
			if last and now > last then
				speed = speed * 0.6 + (d * 1000 / (now - last)) * 0.4
			end
			last = now
			o.send(string.format("%.4f", travel))
		end,
		finish = function(e)
			if not live then
				return
			end
			live = false
			if e and e.cancelled then
				o.send('cancel')
				return
			end
			local still = not last or ms(e) - last > 90
			o.send(string.format("end:%.3f", still and 0 or speed))
		end,
	}
end

return M
