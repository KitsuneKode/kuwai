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
	local travel, sent, last = 0, 0, nil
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
		end,
		update = function(e)
			travel = travel + dy(e)
			local now = ms(e)
			if not last or now - last >= o.gap or now < last then
				flush(now)
			end
		end,
		finish = function(e)
			flush(ms(e))
		end,
	}
end

function M.pull(o)
	local travel, speed, last, live = 0, 0, nil, false
	return {
		start = function()
			travel, speed, last, live = 0, 0, nil, o.allowed()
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
			local still = e and e.cancelled or not last or ms(e) - last > 90
			o.send(string.format("end:%.3f", still and 0 or speed))
		end,
	}
end

return M
