--!strict

local zeron = require("./zeron")("dev-ops")
local git = require("@ds/git")
local Badge = require("@ds/badge")
local col = require("./collector")(zeron)
local Page = require("./page")(zeron, col)

local function semantic_ink(pct: number): string
	if pct >= 85 then
		return "$zeron.visual.series.rose"
	elseif pct >= 70 then
		return "$zeron.visual.series.amber"
	end
	return "$accent"
end

local function health_ink(health: string): string
	if health == "critical" then
		return "$zeron.visual.series.rose"
	elseif health == "strained" then
		return "$zeron.visual.series.amber"
	elseif health == "busy" then
		return "$accent"
	end
	return "$text.tertiary"
end

-- Crisp 12x12 vector icons matching Zeron's 1.35px stroke weight
local function port_icon(color: string): Node
	return ui.canvas {
		w = 12,
		h = 12,
		draw = function(c)
			c:stroke(ui.path():arc(6, 6, 4.5, 0, 360), color, 1.3)
			c:line(1.8, 6, 10.2, 6, color, 1.1)
			c:line(6, 1.8, 6, 10.2, color, 1.1)
		end,
	}
end

local function docker_icon(color: string): Node
	return ui.canvas {
		w = 12,
		h = 12,
		draw = function(c)
			-- Isometric container cube
			c:line(6, 1.4, 10.4, 3.8, color, 1.3)
			c:line(10.4, 3.8, 10.4, 8.4, color, 1.3)
			c:line(10.4, 8.4, 6, 10.8, color, 1.3)
			c:line(6, 10.8, 1.6, 8.4, color, 1.3)
			c:line(1.6, 8.4, 1.6, 3.8, color, 1.3)
			c:line(1.6, 3.8, 6, 1.4, color, 1.3)
			c:line(1.8, 3.9, 6, 6.2, color, 1.1)
			c:line(10.2, 3.9, 6, 6.2, color, 1.1)
			c:line(6, 6.2, 6, 10.6, color, 1.1)
		end,
	}
end

local function meter_row(label: string, pct: number, color: string): Node
	local p = math.clamp(math.floor(pct + 0.5), 0, 100)
	return ui.row {
		w_full = true,
		items = "center",
		gap = "$space.2",
		ui.text {
			label,
			w = 26,
			shrink = 0,
			text_size = "$font.size.xs",
			font = "$font.mono",
			color = "$text.tertiary",
		},
		ui.row {
			grow = 1,
			min_w = 0,
			h = 4,
			rounded = "$radius.full",
			bg = "$zeron.secondary.bg",
			ui.show(p > 0, ui.div { grow = p, h = 4, bg = color, rounded = "$radius.full" }),
			ui.show(p < 100, ui.div { grow = 100 - p, h = 4 }),
		},
		ui.row {
			w = 30,
			shrink = 0,
			justify = "end",
			ui.text {
				`{p}%`,
				text_size = "$font.size.xs",
				weight = "$font.weight.medium",
				font = "$font.mono",
				color = if p >= 70 then color else "$text.primary",
			},
		},
	}
end

zeron.page {
	id = "monitor",
	title = zeron.t("page.title"),
	icon = "cloud",
	build = function(page: any): Node
		return Page { page = page }
	end,
}

zeron.place {
	at = ".session-title",
	after = function(): Node
		local session = zeron.need("session")
		local id = session.id
		return ui.presence(function(): string
			if zeron.setting("show_session_badges"):get() == false then
				return "off"
			end
			local info = zeron.context_of("session", id) or {}
			local matched = col.ports_for_cwd(info.cwd)
			if #matched == 0 then
				return "none"
			end
			return `{matched[1].port}:{#matched}`
		end, function(key: string): Node
			if key == "off" or key == "none" then
				return ui.div {}
			end
			local info = zeron.context_of("session", id) or {}
			local matched = col.ports_for_cwd(info.cwd)
			if #matched == 0 then
				return ui.div {}
			end
			local first = matched[1]
			local extra = if #matched > 1 then ` +{#matched - 1}` else ""
			return ui.div {
				class = "dev-ops-session-badge",
				shrink = 0,
				cursor = "pointer",
				on_click = function()
					zeron.open_url(`http://127.0.0.1:{first.port}`)
				end,
				Badge.Badge {
					`:{first.port}{extra}`,
					icon = "arrow-up-right",
					tone = "accent",
					size = "sm",
					tooltip = zeron.s("board.badge_tooltip", { port = first.port, proc = first.proc }),
				},
			}
		end)
	end,
}

zeron.place {
	at = "#sidebar",
	after = function(): Node
		return ui.presence(function(): string
			if zeron.setting("show_sidebar_meter"):get() == false then
				return "off"
			end
			local s = col.snap:get()
			if not s then
				return "init"
			end
			return `{col.last_at:get()}:{s.ram_pct}:{math.floor(s.cpu_pct or 0)}:{#col.visible_ports()}:{#col.containers:get()}`
		end, function(key: string): Node
			if key == "off" or key == "init" then
				return ui.div {}
			end
			local s = col.snap:peek()
			if not s then
				return ui.div {}
			end
			local cpu = math.floor((s.cpu_pct or 0) + 0.5)
			local hcol = health_ink(s.health)
			local cpu_ink = semantic_ink(cpu)
			local ram_ink = semantic_ink(s.ram_pct)
			local temp_str = if s.cpu_temp_c then `{math.floor(s.cpu_temp_c + 0.5)}°C` else ""
			local health_label = zeron.s(`health.{s.health}`)
			local vp_n = #col.visible_ports()
			local docker_up = 0
			for _, c in col.containers:peek() do
				if c.state == "running" then
					docker_up += 1
				end
			end

			return ui.div {
				class = "dev-ops-sidebar-footer",
				w_full = true,
				shrink = 0,
				px = "$space.2",
				pt = "$space.2",
				pb = "$space.2",
				ui.column {
					w_full = true,
					px = "$space.3",
					py = "$space.2",
					gap = "$space.2",
					rounded = "$radius.md",
					bg = "$zeron.settings.card",
					border = git.EDGE,
					border_color = if s.health == "critical" then "$zeron.visual.series.rose" elseif s.health == "strained" then "$zeron.visual.series.amber" else "$zeron.settings.edge",
					hover = { bg = "$hover" },
					cursor = "pointer",
					on_click = function()
						col.refresh()
						zeron.toast(zeron.s("board.pill_tooltip", {
							health = health_label,
							cpu = cpu,
							temp = if temp_str ~= "" then temp_str else "—",
							ram_used = col.fmt_gb(s.ram_used_mb),
							ram_total = col.fmt_gb(s.ram_total_mb),
							ram_pct = s.ram_pct,
							ports = vp_n,
							running = docker_up,
						}))
					end,
					meter_row("CPU", cpu, cpu_ink),
					meter_row("RAM", s.ram_pct, ram_ink),
					ui.row {
						w_full = true,
						items = "center",
						gap = "$space.3",
						ui.row {
							shrink = 0,
							items = "center",
							gap = "$space.1",
							port_icon(if vp_n > 0 then "$accent" else "$text.tertiary"),
							ui.text { tostring(vp_n), text_size = "$font.size.xs", font = "$font.mono", color = if vp_n > 0 then "$text.primary" else "$text.tertiary" },
						},
						ui.row {
							shrink = 0,
							items = "center",
							gap = "$space.1",
							docker_icon(if docker_up > 0 then "$accent" else "$text.tertiary"),
							ui.text { tostring(docker_up), text_size = "$font.size.xs", font = "$font.mono", color = if docker_up > 0 then "$text.primary" else "$text.tertiary" },
						},
						ui.div { grow = 1 },
						ui.row {
							shrink = 0,
							items = "center",
							gap = "$space.1",
							ui.div { w = 5, h = 5, shrink = 0, rounded = "$radius.full", bg = hcol },
							ui.text {
								if temp_str ~= "" then temp_str else health_label,
								text_size = "$font.size.xs",
								font = "$font.mono",
								color = "$text.tertiary",
							},
						},
					},
				},
			}
		end)
	end,
}

ui.command {
	id = "dev-ops-refresh",
	title = zeron.s("command.refresh"),
	run = function()
		col.refresh()
	end,
}
