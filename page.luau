--!strict

local git = require("@ds/git")
local Badge = require("@ds/badge")
local Button = require("@ds/button")
local IconButton = require("@ds/icon_button").IconButton
local Text = require("@ds/text")
local FadeText = require("@ds/fade_text")
local Tabs = require("@ds/tabs")
local SearchField = require("@ds/search_field")
local EmptyState = require("@ds/empty_state")
local banner = require("@ds/banner")
local Tooltip = require("@ds/tooltip")
local ListRow = require("@ds/list_row").ListRow

local BREAKDOWN_TONES = {
	"$accent",
	"$zeron.visual.series.sky",
	"$zeron.visual.series.violet",
	"$text.secondary",
	"$text.tertiary",
}

local function fmt_mem(mb: number): string
	if mb >= 1024 then
		return string.format("%.2f GiB", mb / 1024)
	end
	return string.format("%.0f MB", mb)
end

local function fmt_rate(kbps: number): string
	if kbps >= 1024 then
		return string.format("%.1f MB/s", kbps / 1024)
	end
	return string.format("%.0f KB/s", kbps)
end

local function short_path(path: string): string
	if path == "" then
		return "—"
	end
	local home = string.match(path, "^(/home/[^/]+)")
	if home then
		return "~" .. string.sub(path, #home + 1)
	end
	return path
end

-- Restrained semantic palette: neutral/accent for normal states; amber/rose ONLY for real pressure.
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
	return "$text.secondary"
end

local function dot(color: string, size: number?): Node
	local sz = size or 6
	return ui.div { w = sz, h = sz, shrink = 0, rounded = "$radius.full", bg = color }
end

local function port_icon(color: string): Node
	return ui.canvas {
		w = 13,
		h = 13,
		draw = function(c)
			c:stroke(ui.path():arc(6.5, 6.5, 4.8, 0, 360), color, 1.3)
			c:line(2, 6.5, 11, 6.5, color, 1.1)
			c:line(6.5, 2, 6.5, 11, color, 1.1)
		end,
	}
end

local function docker_icon(color: string): Node
	return ui.canvas {
		w = 13,
		h = 13,
		draw = function(c)
			c:line(6.5, 1.5, 11.2, 4.1, color, 1.3)
			c:line(11.2, 4.1, 11.2, 9.0, color, 1.3)
			c:line(11.2, 9.0, 6.5, 11.6, color, 1.3)
			c:line(6.5, 11.6, 1.8, 9.0, color, 1.3)
			c:line(1.8, 9.0, 1.8, 4.1, color, 1.3)
			c:line(1.8, 4.1, 6.5, 1.5, color, 1.3)
			c:line(2.0, 4.2, 6.5, 6.7, color, 1.1)
			c:line(11.0, 4.2, 6.5, 6.7, color, 1.1)
			c:line(6.5, 6.7, 6.5, 11.4, color, 1.1)
		end,
	}
end

local function hairline_bar(pct: number, color: string): Node
	local p = math.clamp(math.floor(pct + 0.5), 0, 100)
	return ui.row {
		w_full = true,
		h = 3,
		rounded = "$radius.full",
		bg = "$zeron.secondary.bg",
		ui.show(p > 0, ui.div { grow = p, h = 3, bg = color, rounded = "$radius.full" }),
		ui.show(p < 100, ui.div { grow = 100 - p, h = 3 }),
	}
end

local function full_chart(
	points: { any },
	chart_w: number,
	chart_h: number,
	max_val: number,
	hover_state: any,
	series: { { key: string, color: string, stroke: number } }
): Node
	local w = math.max(300, chart_w)
	return ui.div {
		w = w,
		h = chart_h,
		on_pointer_move = function(e: any)
			local n = #points
			if n < 2 then
				hover_state:set(if n == 1 then 1 else nil)
				return
			end
			local pad_l, pad_r = 4, 8
			local plot_w = math.max(10, w - pad_l - pad_r)
			local ratio = math.clamp(((e.local_x or 0) - pad_l) / plot_w, 0, 1)
			local idx = math.clamp(math.floor(ratio * (n - 1) + 1.5), 1, n)
			if hover_state:peek() ~= idx then
				hover_state:set(idx)
			end
		end,
		on_hover = function(inside: boolean)
			if not inside then
				hover_state:set(nil)
			end
		end,
		ui.canvas {
			w = w,
			h = chart_h,
			draw = function(c, cw, ch)
				local pad_l, pad_r, pad_t, pad_b = 4, 8, 10, 10
				local plot_w = math.max(10, cw - pad_l - pad_r)
				local plot_h = math.max(10, ch - pad_t - pad_b)

				for _, frac in { 0, 0.5, 1 } do
					local gy = pad_t + plot_h * frac
					c:line(pad_l, gy, pad_l + plot_w, gy, "$zeron.settings.rule", 1)
				end

				local n = #points
				if n == 0 then
					return
				end
				local hidx = hover_state:get()
				local scale = math.max(1, max_val)

				local function x_of(i: number): number
					if n == 1 then
						return pad_l + plot_w
					end
					return pad_l + (i - 1) * (plot_w / (n - 1))
				end

				local function y_of(v: number): number
					return pad_t + plot_h * (1 - math.clamp(v / scale, 0, 1))
				end

				if hidx and hidx >= 1 and hidx <= n then
					local hx = x_of(hidx)
					c:line(hx, pad_t, hx, pad_t + plot_h, "$text.tertiary", 1)
				end

				for _, s in series do
					if n == 1 then
						local y = y_of(points[1][s.key] or 0)
						c:line(pad_l, y, pad_l + plot_w, y, s.color, s.stroke)
						c:circle(pad_l + plot_w, y, 4, "$zeron.settings.card")
						c:circle(pad_l + plot_w, y, 2.8, s.color)
					else
						local path = ui.path()
						local px, py = x_of(1), y_of(points[1][s.key] or 0)
						path:move(px, py)
						for i = 2, n do
							local x, y = x_of(i), y_of(points[i][s.key] or 0)
							local mx = (px + x) / 2
							path:cubic(mx, py, mx, y, x, y)
							px, py = x, y
						end
						c:stroke(path, s.color, s.stroke, { cap = "round" })
						local fi = if hidx and hidx >= 1 and hidx <= n then hidx else n
						local fx, fy = x_of(fi), y_of(points[fi][s.key] or 0)
						c:circle(fx, fy, 4.5, "$zeron.settings.card")
						c:circle(fx, fy, 3, s.color)
					end
				end
			end,
		},
	}
end

local function core_bars(cores: { number }, chart_w: number): Node
	local w = math.max(300, chart_w)
	local h = 32
	return ui.canvas {
		w = w,
		h = h,
		draw = function(c, cw, ch)
			local n = #cores
			if n == 0 then
				return
			end
			local gap = 8
			local bar_w = math.max(6, (cw - gap * (n - 1)) / n)
			local max_h = ch - 4
			local sw = math.min(12, bar_w)
			for i = 1, n do
				local pct = math.clamp(cores[i] or 0, 0, 100)
				local x = (i - 1) * (bar_w + gap) + bar_w / 2
				c:line(x, 2, x, ch - 2, "$zeron.secondary.bg", sw)
				local bh = math.max(2, max_h * (pct / 100))
				c:line(x, ch - 2, x, ch - 2 - bh, semantic_ink(pct), sw)
			end
		end,
	}
end

local function service_topology(nodes: { { color: string } }, chart_w: number): Node
	local count = math.min(6, #nodes)
	local h = math.max(96, count * 22 + 16)
	local w = math.max(160, chart_w)
	return ui.canvas {
		w = w,
		h = h,
		draw = function(c, cw, ch)
			local hub_x, hub_y = 18, ch / 2
			local right_x = cw - 12
			local span = math.max(1, ch - 24)
			for i = 1, count do
				local ty = if count == 1 then ch / 2 else 12 + ((i - 1) / (count - 1)) * span
				local mx = (hub_x + right_x) / 2
				local ink = nodes[i].color
				c:stroke(ui.path():move(hub_x + 7, hub_y):cubic(mx, hub_y, mx, ty, right_x - 5, ty), ink, 1.8, { cap = "round" })
				c:circle(right_x, ty, 3.2, ink)
			end
			c:circle(hub_x, hub_y, 9, "$zeron.secondary.bg")
			c:stroke(ui.path():arc(hub_x, hub_y, 9, 0, 360), "$accent", 1.8)
			c:circle(hub_x, hub_y, 3.5, "$accent")
		end,
	}
end

local function matches(haystack: string, query: string): boolean
	if query == "" then
		return true
	end
	local lower = string.lower(haystack)
	for word in string.gmatch(string.lower(query), "%S+") do
		if not string.find(lower, word, 1, true) then
			return false
		end
	end
	return true
end

return function(zeron: any, col: any): (props: { page: any }) -> Node
	return ui.component(function(_props: { page: any }): Node
		local focus_metric = ui.use_state("ram")
		local active_tab = ui.use_state("services")
		local proc_sort = ui.use_state("ram")
		local query = ui.use_state("")
		local width = ui.use_state(0)
		local hover_idx = ui.use_state(nil :: number?)

		local function running_containers(): number
			local n = 0
			for _, c in col.containers:get() do
				if c.state == "running" then
					n += 1
				end
			end
			return n
		end

		local function session_list(): { any }
			local out = {}
			for id, s in zeron.sessions() do
				if type(s) == "table" then
					table.insert(out, {
						id = id,
						title = tostring(s.title or id),
						status = tostring(s.status or "idle"),
						cwd = tostring(s.cwd or ""),
						branch = tostring(s.branch or ""),
					})
				end
			end
			table.sort(out, function(a, b)
				local aw = if a.status == "working" then 0 elseif a.status == "waiting" then 1 else 2
				local bw = if b.status == "working" then 0 elseif b.status == "waiting" then 1 else 2
				if aw ~= bw then
					return aw < bw
				end
				return string.lower(a.title) < string.lower(b.title)
			end)
			return out
		end

		local function working_count(): number
			local n = 0
			for _, s in session_list() do
				if s.status == "working" then
					n += 1
				end
			end
			return n
		end

		local function session_for_cwd(cwd: string): string?
			if cwd == "" then
				return nil
			end
			local norm = string.gsub(cwd, "/+$", "")
			for _, s in zeron.sessions() do
				if type(s) == "table" and type(s.cwd) == "string" and s.cwd ~= "" then
					local scwd = string.gsub(s.cwd, "/+$", "")
					if norm == scwd or string.sub(norm, 1, #scwd + 1) == scwd .. "/" then
						return tostring(s.title or "")
					end
				end
			end
			return nil
		end

		-- Single calm header: Title + understated inline Health status + conditional AI cleanup + Refresh
		local function head(): Node
			return ui.presence(function(): string
				local s = col.snap:get()
				if not s then
					return "init"
				end
				return `{s.health}:{#(s.outside_agents or {}) + #(s.suspects or {})}`
			end, function(): Node
				local s = col.snap:peek()
				local health = if s then s.health else "healthy"
				local hcol = health_ink(health)
				local watch_n = if s then (#(s.outside_agents or {}) + #(s.suspects or {})) else 0
				return ui.row {
					w_full = true,
					gap = "$space.3",
					items = "center",
					Text { zeron.t("board.title"), style = "title", heading = 1, shrink = 0 },
					ui.row {
						shrink = 0,
						px = "$space.2",
						py = "$space.1",
						gap = "$space.1",
						items = "center",
						rounded = "$radius.full",
						bg = "$zeron.secondary.bg",
						dot(hcol, 6),
						ui.text {
							zeron.s(`health.{health}`),
							text_size = "$font.size.xs",
							weight = "$font.weight.medium",
							color = if health == "critical" or health == "strained" then hcol else "$text.secondary",
						},
					},
					ui.div { grow = 1 },
					ui.show(watch_n > 0, Button {
						zeron.t("board.ask_ai_cleanup"),
						tone = "ghost",
						size = "sm",
						on_click = function()
							col.ask_ai_cleanup()
						end,
					}),
					IconButton {
						icon = "refresh",
						label = zeron.s("board.refresh"),
						tone = "quiet",
						on_click = function()
							col.refresh()
						end,
					},
				}
			end, { w_full = true })
		end

		-- Unified Telemetry Stage: 4 hairline-divided KPI selectors on top + ONE generous full-width chart below
		local function telemetry_stage(): Node
			return ui.presence(function(): string
				return `{col.last_at:get()}:{focus_metric:get()}:{running_containers()}:{#col.containers:get()}:{working_count()}:{math.floor(width:get() / 40)}`
			end, function(): Node
				local s = col.snap:peek()
				local hist = col.history:peek() or {}
				if not s then
					return ui.div {}
				end

				local mode = focus_metric:peek()
				local w = width:peek()
				local stage_w = math.min(912, math.max(360, (if w > 0 then w else 860) - 80))

				local cpu = math.floor((s.cpu_pct or 0) + 0.5)
				local cpu_col = semantic_ink(cpu)
				local ram_col = semantic_ink(s.ram_pct)
				local temp_str = if s.cpu_temp_c then `{math.floor(s.cpu_temp_c + 0.5)}°C` else "—"
				local gpu_str = if s.gpu_temp_c then `{math.floor(s.gpu_temp_c + 0.5)}°C` else "—"
				local nvme_str = if s.nvme_temp_c then `{math.floor(s.nvme_temp_c + 0.5)}°C` else "—"
				local bat_str = if s.bat_pct then (if s.bat_watts then `{s.bat_pct}% · {s.bat_watts}W` else `{s.bat_pct}%`) else "AC"
				local vp = col.visible_ports()
				local cs = col.containers:peek()
				local running = running_containers()

				local function kpi_cell(id: string, label: string, primary: string, sub: string, alert_col: string?): Node
					local selected = mode == id
					return ui.column {
						grow = 1,
						min_w = 0,
						px = "$space.4",
						py = "$space.3",
						gap = "$space.1",
						bg = if selected then "$zeron.secondary.bg" else nil,
						hover = { bg = "$hover" },
						cursor = "pointer",
						on_click = function()
							hover_idx:set(nil)
							focus_metric:set(id)
						end,
						ui.row {
							w_full = true,
							items = "center",
							gap = "$space.2",
							Text { label, style = "caption", tone = if selected then "primary" else "tertiary", grow = 1, min_w = 0 },
							ui.show(alert_col ~= nil, dot(alert_col or "$accent", 6)),
						},
						ui.text {
							primary,
							text_size = "$font.size.lg",
							weight = "$font.weight.medium",
							font = "$font.mono",
							color = "$text.primary",
						},
						Text { sub, style = "caption", tone = "tertiary", truncate = true },
					}
				end

				local vrule = function(): Node
					return ui.div { w = 1, shrink = 0, bg = "$zeron.settings.rule" }
				end

				local strip = ui.row {
					w_full = true,
					kpi_cell(
						"cpu",
						zeron.s("board.card_cpu"),
						`{string.format("%.1f", s.cpu_pct or 0)}%`,
						`{temp_str} · Load {s.load1}`,
						if cpu >= 70 then cpu_col else nil
					),
					vrule(),
					kpi_cell(
						"ram",
						zeron.s("board.card_ram"),
						`{s.ram_pct}%`,
						`{col.fmt_gb(s.ram_used_mb)} / {col.fmt_gb(s.ram_total_mb)}G`,
						if s.ram_pct >= 70 then ram_col else nil
					),
					vrule(),
					kpi_cell(
						"io",
						zeron.s("board.card_io"),
						`↓{fmt_rate(s.net_rx_kbps or 0)}`,
						`GPU {gpu_str} · BAT {bat_str}`,
						nil
					),
					vrule(),
					kpi_cell(
						"services",
						zeron.s("board.card_svc"),
						`{#vp} / {running}`,
						zeron.s("board.card_svc_icons_sub", { ports = #vp, docker = running, working = working_count() }),
						if #vp > 0 or running > 0 then "$accent" else nil
					),
				}

				-- Dedicated full-width detail canvas for the selected metric
				local detail: Node
				if mode == "cpu" then
					detail = ui.column {
						w_full = true,
						px = "$space.4",
						py = "$space.4",
						gap = "$space.3",
						ui.row {
							w_full = true,
							items = "center",
							gap = "$space.3",
							Text {
								function(): string
									local idx = hover_idx:get()
									if idx and hist[idx] then
										return zeron.s("board.scrub_cpu", { at = hist[idx].ts, cpu = math.floor((hist[idx].cpu_pct or 0) + 0.5) })
									end
									return zeron.s("board.stage_cpu_hint", { cores = s.cpu_cores or 1 })
								end,
								style = "caption",
								tone = "secondary",
								grow = 1,
							},
							ui.text { "100%", text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary", shrink = 0 },
						},
						full_chart(hist, stage_w, 132, 100, hover_idx, {
							{ key = "cpu_pct", color = cpu_col, stroke = 2.2 },
						}),
						ui.div { h = 1, w_full = true, bg = "$zeron.settings.rule" },
						ui.column {
							w_full = true,
							gap = "$space.2",
							ui.row {
								w_full = true,
								items = "center",
								Text { zeron.s("board.cores_title", { cores = #(s.per_core or {}) }), style = "caption", tone = "tertiary", grow = 1 },
								ui.text { `{temp_str} · Load {s.load1}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary" },
							},
							core_bars(s.per_core or {}, stage_w),
						},
					}
				elseif mode == "io" then
					local net_peak = 64.0
					for _, pt in hist do
						net_peak = math.max(net_peak, pt.net_rx or 0, pt.net_tx or 0)
					end
					detail = ui.column {
						w_full = true,
						px = "$space.4",
						py = "$space.4",
						gap = "$space.3",
						ui.row {
							w_full = true,
							items = "center",
							gap = "$space.3",
							Text {
								function(): string
									local idx = hover_idx:get()
									if idx and hist[idx] then
										return zeron.s("board.scrub_net", {
											at = hist[idx].ts,
											rx = fmt_rate(hist[idx].net_rx or 0),
											tx = fmt_rate(hist[idx].net_tx or 0),
										})
									end
									return zeron.s("board.stage_io_hint")
								end,
								style = "caption",
								tone = "secondary",
								grow = 1,
							},
							ui.row { shrink = 0, items = "center", gap = "$space.1", dot("$accent"), ui.text { `↓{fmt_rate(s.net_rx_kbps or 0)}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.secondary" } },
							ui.row { shrink = 0, items = "center", gap = "$space.1", dot("$text.tertiary"), ui.text { `↑{fmt_rate(s.net_tx_kbps or 0)}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary" } },
						},
						full_chart(hist, stage_w, 132, net_peak, hover_idx, {
							{ key = "net_tx", color = "$text.tertiary", stroke = 1.6 },
							{ key = "net_rx", color = "$accent", stroke = 2.2 },
						}),
						ui.div { h = 1, w_full = true, bg = "$zeron.settings.rule" },
						ui.row {
							w_full = true,
							gap = "$space.4",
							items = "center",
							ui.text { `GPU {gpu_str}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.secondary" },
							ui.text { `NVMe {nvme_str}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.secondary" },
							ui.text { `Disk {string.format("%.1f MB/s", s.disk_rw_mbs or 0)}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.secondary" },
							ui.text { `Battery {bat_str}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.secondary", grow = 1 },
						},
					}
				elseif mode == "services" then
					local topo_nodes: { { label: string, sub: string, color: string, url: string? } } = {}
					for _, p in vp do
						if #topo_nodes >= 6 then
							break
						end
						table.insert(topo_nodes, {
							label = `:{p.port}  {p.proc}`,
							sub = `{fmt_mem(p.mb or 0)}`,
							color = if p.is_system then "$text.tertiary" else "$accent",
							url = `http://127.0.0.1:{p.port}`,
						})
					end
					for _, c in cs do
						if #topo_nodes >= 6 then
							break
						end
						if c.state == "running" then
							table.insert(topo_nodes, {
								label = if c.first_port then `:{c.first_port}  {c.name}` else c.name,
								sub = c.image,
								color = "$zeron.visual.series.sky",
								url = if c.first_port then `http://127.0.0.1:{c.first_port}` else nil,
							})
						end
					end
					if #topo_nodes == 0 then
						detail = ui.column {
							w_full = true,
							px = "$space.4",
							py = "$space.5",
							items = "center",
							Text { zeron.t("board.topo_empty"), style = "caption", tone = "tertiary" },
						}
					else
						local chips: { Node } = {}
						for _, n in topo_nodes do
							table.insert(chips, ui.row {
								w_full = true,
								h = 22,
								px = "$space.2",
								gap = "$space.2",
								items = "center",
								rounded = "$radius.sm",
								hover = if n.url then { bg = "$hover" } else nil,
								cursor = if n.url then "pointer" else nil,
								on_click = if n.url
									then function()
										zeron.open_url(n.url :: string)
									end
									else nil,
								ui.text { n.label, text_size = "$font.size.xs", font = "$font.mono", color = "$text.primary", grow = 1 },
								ui.text { n.sub, text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary", shrink = 0 },
							})
						end
						detail = ui.column {
							w_full = true,
							px = "$space.4",
							py = "$space.4",
							gap = "$space.3",
							ui.row {
								w_full = true,
								items = "center",
								Text { zeron.t("board.stage_svc_hint"), style = "caption", tone = "secondary", grow = 1 },
								ui.text { "127.0.0.1", text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary" },
							},
							ui.row {
								w_full = true,
								items = "center",
								gap = "$space.3",
								ui.text { "HOST", text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary", shrink = 0 },
								service_topology(topo_nodes, math.min(340, math.floor(stage_w * 0.42))),
								ui.column { grow = 1, min_w = 0, gap = "$zeron.space.hair", table.unpack(chips) },
							},
						}
					end
				else
					-- Default: Memory (RAM + AI trend + stacked breakdown)
					local segs: { Node } = {}
					local legends: { Node } = {}
					local total = math.max(1, s.ram_total_mb)
					local shown_mb = 0
					for i = 1, math.min(4, #s.ai_groups) do
						local g = s.ai_groups[i]
						local pct = math.max(1, math.floor(100 * g.mb / total))
						local ink = BREAKDOWN_TONES[i]
						shown_mb += g.mb
						table.insert(segs, ui.div { grow = pct, h = 7, bg = ink })
						table.insert(legends, ui.row {
							shrink = 0,
							items = "center",
							gap = "$space.1",
							dot(ink, 6),
							ui.text { `{g.name} {fmt_mem(g.mb)}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.secondary" },
						})
					end
					local other_used = math.max(0, s.ram_used_mb - shown_mb)
					if other_used >= 128 then
						table.insert(segs, ui.div { grow = math.max(1, math.floor(100 * other_used / total)), h = 7, bg = "$text.tertiary" })
					end
					table.insert(segs, ui.div { grow = math.max(1, math.floor(100 * s.ram_avail_mb / total)), h = 7, bg = "$zeron.secondary.bg" })

					detail = ui.column {
						w_full = true,
						px = "$space.4",
						py = "$space.4",
						gap = "$space.3",
						ui.row {
							w_full = true,
							items = "center",
							gap = "$space.3",
							Text {
								function(): string
									local idx = hover_idx:get()
									if idx and hist[idx] then
										return zeron.s("board.scrub_ram", { at = hist[idx].ts, ram = hist[idx].ram_pct, ai = hist[idx].ai_pct })
									end
									return zeron.s("board.stage_ram_hint", { avail = col.fmt_gb(s.ram_avail_mb), swap = col.fmt_gb(s.swap_used_mb) })
								end,
								style = "caption",
								tone = "secondary",
								grow = 1,
							},
							ui.row { shrink = 0, items = "center", gap = "$space.1", dot(ram_col), ui.text { `RAM {s.ram_pct}%`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.secondary" } },
							ui.row { shrink = 0, items = "center", gap = "$space.1", dot("$text.tertiary"), ui.text { `AI {col.fmt_gb(s.ai_total_mb)}G`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary" } },
						},
						full_chart(hist, stage_w, 132, 100, hover_idx, {
							{ key = "ai_pct", color = "$text.tertiary", stroke = 1.6 },
							{ key = "ram_pct", color = ram_col, stroke = 2.2 },
						}),
						ui.div { h = 1, w_full = true, bg = "$zeron.settings.rule" },
						ui.column {
							w_full = true,
							gap = "$space.2",
							ui.row {
								w_full = true,
								h = 7,
								gap = "$zeron.space.hair",
								rounded = "$radius.full",
								overflow = "hidden",
								bg = "$zeron.secondary.bg",
								table.unpack(segs),
							},
							ui.row {
								w_full = true,
								gap = "$space.3",
								items = "center",
								table.unpack(legends),
							},
						},
					}
				end

				return git.card(strip, { detail })
			end, { w_full = true })
		end

		local function tab_bar(): Node
			return ui.presence(function(): string
				local s = col.snap:get()
				local sn = #col.visible_ports() + #col.containers:get()
				local gn = if s then #s.ai_groups else 0
				local wn = if s then (#(s.outside_agents or {}) + #(s.suspects or {})) else 0
				local pn = if s then #s.top_procs else 0
				return `{sn}:{gn}:{wn}:{pn}:{#session_list()}`
			end, function(): Node
				local s = col.snap:peek()
				local sn = #col.visible_ports() + #col.containers:peek()
				local gn = if s then #s.ai_groups else 0
				local wn = if s then (#(s.outside_agents or {}) + #(s.suspects or {})) else 0
				local pn = if s then #s.top_procs else 0
				return Tabs {
					value = active_tab,
					options = {
						{ value = "services", label = zeron.s("board.tabs.services", { n = sn }) },
						{ value = "groups", label = zeron.s("board.tabs.groups", { n = gn }) },
						{ value = "suspects", label = zeron.s("board.tabs.suspects", { n = wn }) },
						{ value = "procs", label = zeron.s("board.tabs.procs", { n = pn }) },
						{ value = "sessions", label = zeron.s("board.tabs.sessions", { n = #session_list() }) },
					},
					label = zeron.s("board.title"),
					on_change = function(v: any)
						active_tab:set(tostring(v))
						query:set("")
					end,
				}
			end, { w_full = true })
		end

		local function proc_action_buttons(p: any): Node
			return ui.row {
				w = 136,
				shrink = 0,
				gap = "$space.1",
				items = "center",
				justify = "end",
				Button {
					zeron.t("board.what_is_this"),
					tone = "ghost",
					size = "sm",
					on_click = function()
						col.ask_ai_process(p)
					end,
				},
				ui.row {
					w = 72,
					shrink = 0,
					justify = "end",
					items = "center",
					if p.protected
						then Text { zeron.t("board.protected"), style = "caption", tone = "tertiary" }
						else Button {
							function(): string
								local fm = col.force_pids:get() or {}
								if fm[p.pid] then
									return zeron.s("board.force_kill")
								elseif col.confirm_pid:get() == p.pid then
									return zeron.s("board.confirm_stop")
								end
								return zeron.s("board.stop")
							end,
							tone = "ghost",
							size = "sm",
							disabled = function(): boolean
								return col.busy:get()
							end,
							on_click = function()
								col.request_stop(p.pid)
							end,
						},
				},
			}
		end

		local function section_divider(label: string): Node
			return ui.row {
				w_full = true,
				px = "$space.4",
				py = "$space.2",
				bg = "$zeron.secondary.bg",
				items = "center",
				Text { label, style = "caption", tone = "tertiary", grow = 1 },
			}
		end

		-- Single unified Services card (no fragmented multi-card stacking)
		local function services_body(): Node
			local search = ui.div {
				w_full = true,
				px = "$space.2",
				py = "$space.1",
				SearchField {
					value = query,
					placeholder = zeron.s("board.search_services"),
					name = zeron.s("board.search_services"),
					size = "sm",
					quiet = true,
					w_full = true,
				},
			}
			local rows = ui.presence(function(): string
				return `{query:get()}:{col.last_at:get()}:{#col.containers:get()}:{tostring(col.confirm_pid:get())}`
			end, function(): Node
				local q = query:peek()
				local s = col.snap:peek()
				local vp = col.visible_ports()
				local cs = col.containers:peek()
				local comp = if s then (s.compose or {}) else {}
				local err_now = col.docker_error:peek()

				local list: { Node } = {}
				local function add(node: Node)
					if #list > 0 then
						table.insert(list, git.rule())
					end
					table.insert(list, node)
				end

				if #comp > 0 then
					add(section_divider(zeron.s("board.compose_heading")))
					for _, t in comp do
						add(ui.row {
							w_full = true,
							px = "$space.4",
							py = "$space.3",
							gap = "$space.3",
							items = "center",
							hover = { bg = "$hover" },
							Badge.Badge { t.file, icon = "folder", size = "sm" },
							ui.column {
								grow = 1,
								min_w = 0,
								gap = "$space.1",
								FadeText { t.name, text_size = "$font.size.md", weight = "$font.weight.medium", color = "$text.primary" },
								Text { short_path(t.cwd), style = "caption", tone = "tertiary", truncate = true },
							},
							ui.row {
								shrink = 0,
								gap = "$space.1",
								Button {
									zeron.t("board.compose_up"),
									tone = "ghost",
									size = "sm",
									disabled = function(): boolean
										return col.busy:get()
									end,
									on_click = function()
										col.compose_action(t, "up")
									end,
								},
								Button {
									zeron.t("board.compose_down"),
									tone = "ghost",
									size = "sm",
									disabled = function(): boolean
										return col.busy:get()
									end,
									on_click = function()
										col.compose_action(t, "down")
									end,
								},
							},
						})
					end
				end

				local matched_ports: { any } = {}
				for _, p in vp do
					if matches(`{p.port} {p.proc} {p.cwd} {p.cmd}`, q) then
						table.insert(matched_ports, p)
					end
				end
				if #matched_ports > 0 then
					add(ui.row {
						w_full = true,
						px = "$space.4",
						py = "$space.2",
						gap = "$space.2",
						bg = "$zeron.secondary.bg",
						items = "center",
						port_icon("$text.tertiary"),
						Text { zeron.s("board.ports_heading"), style = "caption", tone = "tertiary", grow = 1 },
					})
					for _, p in matched_ports do
						local url = `http://127.0.0.1:{p.port}`
						local sname = session_for_cwd(p.cwd)
						add(ui.row {
							w_full = true,
							px = "$space.4",
							py = "$space.3",
							gap = "$space.3",
							items = "center",
							hover = { bg = "$hover" },
							ui.row {
								shrink = 0,
								px = "$space.2",
								py = "$space.1",
								rounded = "$radius.sm",
								bg = "$zeron.secondary.bg",
								hover = { bg = "$hover" },
								cursor = "pointer",
								items = "center",
								gap = "$space.1",
								on_click = function()
									zeron.open_url(url)
								end,
								dot(if p.is_system then "$text.tertiary" else "$accent", 5),
								ui.text {
									`:{p.port}`,
									text_size = "$font.size.xs",
									weight = "$font.weight.medium",
									font = "$font.mono",
									color = "$text.primary",
								},
							},
							ui.column {
								grow = 1,
								min_w = 0,
								gap = "$space.1",
								ui.row {
									w_full = true,
									gap = "$space.2",
									items = "center",
									FadeText { p.proc, text_size = "$font.size.md", weight = "$font.weight.medium", color = "$text.primary" },
									ui.text { `PID {p.pid}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary", shrink = 0 },
									ui.show(sname ~= nil and sname ~= "", Badge.Badge { sname or "", icon = "git-branch", size = "sm", max_w = 150 }),
								},
								Text { short_path(p.cwd ~= "" and p.cwd or p.cmd), style = "caption", tone = "tertiary", truncate = true },
							},
							ui.text {
								`{string.format("%.1f%%", p.cpu or 0)} · {fmt_mem(p.mb or 0)}`,
								text_size = "$font.size.xs",
								font = "$font.mono",
								color = "$text.tertiary",
								shrink = 0,
							},
							ui.row {
								shrink = 0,
								gap = "$space.1",
								items = "center",
								Button {
									zeron.t("board.open"),
									tone = "ghost",
									size = "sm",
									on_click = function()
										zeron.open_url(url)
									end,
								},
								IconButton {
									icon = "copy",
									label = zeron.s("board.copy"),
									tooltip = Tooltip { zeron.t("board.copy") },
									tone = "quiet",
									on_click = function()
										ui.clipboard.write(url)
										zeron.toast(zeron.s("board.copied", { url = url }))
									end,
								},
								ui.show(not p.is_system, Button {
									function(): string
										local fm = col.force_pids:get() or {}
										if fm[p.pid] then
											return zeron.s("board.force_kill")
										elseif col.confirm_pid:get() == p.pid then
											return zeron.s("board.confirm_stop")
										end
										return zeron.s("board.stop")
									end,
									tone = "ghost",
									size = "sm",
									disabled = function(): boolean
										return col.busy:get()
									end,
									on_click = function()
										col.request_stop(p.pid)
									end,
								}),
							},
						})
					end
				end

				if err_now then
					add(ui.div {
						w_full = true,
						px = "$space.4",
						py = "$space.3",
						banner.Callout { tone = "warning", title = zeron.s("board.docker_unavailable"), body = err_now },
					})
				else
					local matched_c: { any } = {}
					for _, c in cs do
						if matches(`{c.name} {c.image} {c.project} {c.ports}`, q) then
							table.insert(matched_c, c)
						end
					end
					if #matched_c > 0 then
						add(ui.row {
							w_full = true,
							px = "$space.4",
							py = "$space.2",
							gap = "$space.2",
							bg = "$zeron.secondary.bg",
							items = "center",
							docker_icon("$text.tertiary"),
							Text { zeron.s("board.docker_heading"), style = "caption", tone = "tertiary", grow = 1 },
						})
						for _, c in matched_c do
							local is_running = c.state == "running"
							add(ui.row {
								w_full = true,
								px = "$space.4",
								py = "$space.3",
								gap = "$space.3",
								items = "center",
								hover = { bg = "$hover" },
								dot(if is_running then "$accent" else "$text.tertiary", 6),
								ui.column {
									grow = 1,
									min_w = 0,
									gap = "$space.1",
									ui.row {
										w_full = true,
										gap = "$space.2",
										items = "center",
										FadeText { c.name, text_size = "$font.size.md", weight = "$font.weight.medium", color = "$text.primary" },
										ui.show(c.project ~= "", Badge.Badge { c.project, size = "sm" }),
										ui.show(c.first_port ~= nil and is_running, ui.div {
											cursor = "pointer",
											shrink = 0,
											on_click = function()
												if c.first_port then
													zeron.open_url(`http://127.0.0.1:{c.first_port}`)
												end
											end,
											Badge.Badge { `:{c.first_port or 0}`, icon = "arrow-up-right", size = "sm" },
										}),
									},
									Text { `{c.image} · {c.status}`, style = "caption", tone = "tertiary", truncate = true },
								},
								ui.row {
									shrink = 0,
									gap = "$space.1",
									items = "center",
									ui.show(not is_running, Button {
										zeron.t("board.start"),
										tone = "ghost",
										size = "sm",
										disabled = function(): boolean
											return col.busy:get()
										end,
										on_click = function()
											col.docker_action("start", c.name)
										end,
									}),
									ui.show(is_running, Button {
										zeron.t("board.restart"),
										tone = "ghost",
										size = "sm",
										disabled = function(): boolean
											return col.busy:get()
										end,
										on_click = function()
											col.docker_action("restart", c.name)
										end,
									}),
									ui.show(is_running, Button {
										zeron.t("board.stop"),
										tone = "ghost",
										size = "sm",
										disabled = function(): boolean
											return col.busy:get()
										end,
										on_click = function()
											col.docker_action("stop", c.name)
										end,
									}),
								},
							})
						end
					end
				end

				if #list == 0 then
					return ui.column {
						w_full = true,
						py = "$space.6",
						px = "$space.4",
						EmptyState {
							icon = if q ~= "" then "search" else "cloud",
							title = zeron.s("board.empty_services_title"),
							body = zeron.s("board.empty_services_body"),
						},
					}
				end
				return ui.column { w_full = true, table.unpack(list) }
			end, { w_full = true })

			return git.card(search, { rows })
		end

		local function groups_body(): Node
			return ui.presence(function(): string
				return tostring(col.last_at:get())
			end, function(): Node
				local s = col.snap:peek()
				local groups = if s then s.ai_groups else {}
				if #groups == 0 then
					return EmptyState { icon = "document", title = zeron.s("board.empty_title"), body = zeron.s("board.empty_body"), fill = true }
				end
				local max_mb = math.max(1, groups[1].mb)
				local total_ram = if s then math.max(1, s.ram_total_mb) else 1
				local rows: { Node } = {}
				for _, g in groups do
					if #rows > 0 then
						table.insert(rows, git.rule())
					end
					local share_pct = 100 * g.mb / total_ram
					local ink = if g.mb >= 2000 then "$zeron.visual.series.amber" else "$accent"
					local rel_pct = math.max(2, math.floor(100 * g.mb / max_mb))
					table.insert(rows, ui.column {
						w_full = true,
						px = "$space.4",
						py = "$space.3",
						gap = "$space.2",
						hover = { bg = "$hover" },
						ui.row {
							w_full = true,
							gap = "$space.3",
							items = "center",
							FadeText { g.name, grow = 1, min_w = 0, text_size = "$font.size.md", weight = "$font.weight.medium", color = "$text.primary" },
							Text { zeron.s("board.procs_count", { n = g.procs }), style = "caption", tone = "tertiary", shrink = 0 },
							ui.text {
								string.format("CPU %.1f%%", g.cpu or 0),
								text_size = "$font.size.xs",
								font = "$font.mono",
								color = if (g.cpu or 0) >= 25 then "$zeron.visual.series.amber" else "$text.tertiary",
								shrink = 0,
							},
							ui.text {
								`{fmt_mem(g.mb)} ({string.format("%.1f%%", share_pct)})`,
								text_size = "$font.size.sm",
								weight = "$font.weight.medium",
								font = "$font.mono",
								color = "$text.primary",
								shrink = 0,
							},
						},
						hairline_bar(rel_pct, ink),
					})
				end
				return git.card(nil, rows)
			end, { w_full = true })
		end

		local function suspects_body(): Node
			return ui.presence(function(): string
				return `{col.last_at:get()}:{tostring(col.confirm_pid:get())}`
			end, function(): Node
				local s = col.snap:peek()
				local outside = if s then (s.outside_agents or {}) else {}
				local susp = if s then (s.suspects or {}) else {}
				if #outside == 0 and #susp == 0 then
					return EmptyState {
						icon = "document",
						title = zeron.s("board.empty_watchlist_title"),
						body = zeron.s("board.empty_watchlist_body"),
						fill = true,
					}
				end
				local list: { Node } = {}
				local function add(node: Node)
					if #list > 0 then
						table.insert(list, git.rule())
					end
					table.insert(list, node)
				end
				local function render_group(heading: string, items: { any })
					if #items == 0 then
						return
					end
					add(section_divider(heading))
					for _, p in items do
						add(ui.row {
							w_full = true,
							px = "$space.4",
							py = "$space.3",
							gap = "$space.3",
							items = "center",
							hover = { bg = "$hover" },
							ui.column {
								grow = 1,
								min_w = 0,
								gap = "$space.1",
								ui.row {
									w_full = true,
									gap = "$space.2",
									items = "center",
									FadeText { p.name, text_size = "$font.size.md", weight = "$font.weight.medium", color = "$text.primary" },
									ui.text { `PID {p.pid}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary", shrink = 0 },
									ui.show(p.reason ~= nil, Badge.Badge { p.reason or "", tone = "warning", size = "sm" }),
								},
								Text { p.cmd, style = "caption", tone = "tertiary", truncate = true },
							},
							ui.text {
								`{string.format("%.1f%%", p.cpu or 0)} · {fmt_mem(p.mb)}`,
								text_size = "$font.size.xs",
								font = "$font.mono",
								color = "$text.tertiary",
								shrink = 0,
							},
							proc_action_buttons(p),
						})
					end
				end
				render_group(zeron.s("board.outside_heading"), outside)
				render_group(zeron.s("board.suspects_heading"), susp)
				return git.card(nil, list)
			end, { w_full = true })
		end

		local function procs_body(): Node
			local search = ui.row {
				w_full = true,
				px = "$space.2",
				py = "$space.1",
				gap = "$space.2",
				items = "center",
				ui.div {
					grow = 1,
					min_w = 0,
					SearchField {
						value = query,
						placeholder = zeron.s("board.search_procs"),
						name = zeron.s("board.search_procs"),
						size = "sm",
						quiet = true,
						w_full = true,
					},
				},
				Button {
					function(): string
						return if proc_sort:get() == "cpu" then zeron.s("board.sort_cpu") else zeron.s("board.sort_ram")
					end,
					tone = "ghost",
					size = "sm",
					on_click = function()
						proc_sort:set(if proc_sort:peek() == "ram" then "cpu" else "ram")
					end,
				},
			}
			local col_header = ui.row {
				w_full = true,
				px = "$space.4",
				py = "$space.1",
				gap = "$space.3",
				bg = "$zeron.secondary.bg",
				items = "center",
				Text { zeron.t("board.col_proc"), style = "caption", tone = "tertiary", grow = 1, min_w = 0 },
				ui.row { w = 54, shrink = 0, justify = "end", Text { "CPU", style = "caption", tone = "tertiary" } },
				ui.row { w = 74, shrink = 0, justify = "end", Text { zeron.t("board.col_mem"), style = "caption", tone = "tertiary" } },
				ui.row { w = 136, shrink = 0, justify = "end", Text { zeron.t("board.col_actions"), style = "caption", tone = "tertiary" } },
			}
			local rows = ui.presence(function(): string
				return `{query:get()}:{proc_sort:get()}:{col.last_at:get()}:{tostring(col.confirm_pid:get())}`
			end, function(): Node
				local q = query:peek()
				local mode = proc_sort:peek()
				local s = col.snap:peek()
				local procs = if not s then {} elseif mode == "cpu" then (s.top_cpu_procs or s.top_procs) else s.top_procs
				local list: { Node } = {}
				for _, p in procs do
					if matches(`{p.name} {p.pid} {p.cmd}`, q) then
						if #list > 0 then
							table.insert(list, git.rule())
						end
						table.insert(list, ui.row {
							w_full = true,
							px = "$space.4",
							py = "$space.3",
							gap = "$space.3",
							items = "center",
							hover = { bg = "$hover" },
							ui.column {
								grow = 1,
								min_w = 0,
								gap = "$space.1",
								ui.row {
									w_full = true,
									gap = "$space.2",
									items = "center",
									FadeText { p.name, text_size = "$font.size.md", weight = "$font.weight.medium", color = "$text.primary" },
									ui.text { `PID {p.pid}`, text_size = "$font.size.xs", font = "$font.mono", color = "$text.tertiary", shrink = 0 },
								},
								Text { p.cmd, style = "caption", tone = "tertiary", truncate = true },
							},
							ui.row {
								w = 54,
								shrink = 0,
								justify = "end",
								ui.text {
									string.format("%.1f%%", p.cpu or 0),
									text_size = "$font.size.xs",
									font = "$font.mono",
									color = if (p.cpu or 0) >= 25 then "$zeron.visual.series.amber" else "$text.tertiary",
								},
							},
							ui.row {
								w = 74,
								shrink = 0,
								justify = "end",
								ui.text {
									fmt_mem(p.mb),
									text_size = "$font.size.sm",
									weight = "$font.weight.medium",
									font = "$font.mono",
									color = "$text.primary",
								},
							},
							proc_action_buttons(p),
						})
					end
				end
				if #list == 0 then
					return ui.column {
						w_full = true,
						py = "$space.6",
						px = "$space.4",
						EmptyState { icon = "search", title = zeron.s("board.empty_title"), body = zeron.s("board.empty_body") },
					}
				end
				return ui.column { w_full = true, col_header, git.rule(), table.unpack(list) }
			end, { w_full = true })
			return git.card(search, { rows })
		end

		local function sessions_body(): Node
			return ui.presence(function(): string
				local sl = session_list()
				local sig = ""
				for _, s in sl do
					sig ..= `{s.id}:{s.status};`
				end
				return sig
			end, function(): Node
				local sl = session_list()
				if #sl == 0 then
					return EmptyState { icon = "chat-round-line", title = zeron.s("board.empty_title"), body = zeron.s("board.empty_body"), fill = true }
				end
				local rows: { Node } = {}
				for _, s in sl do
					if #rows > 0 then
						table.insert(rows, git.rule())
					end
					local status_dot = if s.status == "working"
						then "$accent"
						elseif s.status == "waiting" then "$zeron.visual.series.amber"
						else "$text.tertiary"
					local tone: string? = if s.status == "working" then "accent" elseif s.status == "waiting" then "warning" else nil
					table.insert(rows, ListRow {
						label = s.title,
						on_click = function()
							zeron.open({ session = s.id })
						end,
						ui.row {
							w_full = true,
							px = "$space.4",
							py = "$space.3",
							gap = "$space.3",
							items = "center",
							dot(status_dot, 6),
							ui.column {
								grow = 1,
								min_w = 0,
								gap = "$space.1",
								FadeText { s.title, text_size = "$font.size.md", weight = "$font.weight.medium", color = "$text.primary" },
								Text { if s.branch ~= "" then `{s.branch} · {short_path(s.cwd)}` else short_path(s.cwd), style = "caption", tone = "tertiary", truncate = true },
							},
							Badge.Badge { s.status, tone = tone :: any, size = "sm" },
						},
					})
				end
				return git.card(nil, rows)
			end, { w_full = true })
		end

		local function gutter(): string
			local w = width:get()
			return if w > 0 and w < 640 then "$space.4" else "$space.6"
		end

		return ui.column {
			class = "dev-ops-page",
			w_full = true,
			h_full = true,
			selectable = true,
			on_resize = function(size)
				local w = math.floor(size.w)
				if w > 0 and w ~= width:peek() then
					width:set(w)
				end
			end,
			ui.scroll {
				w_full = true,
				h_full = true,
				fade = { 16, 16 },
				fade_overflow = true,
				ui.column {
					w_full = true,
					min_h = "100%",
					items = "center",
					px = gutter,
					pt = gutter,
					pb = "$space.6",
					ui.column {
						w_full = true,
						max_w = ui.raw(960, "dev ops board"),
						gap = "$space.5",
						head(),
						telemetry_stage(),
						tab_bar(),
						ui.presence(function(): string
							return active_tab:get()
						end, function(tab: string): Node
							if tab == "groups" then
								return groups_body()
							elseif tab == "suspects" then
								return suspects_body()
							elseif tab == "procs" then
								return procs_body()
							elseif tab == "sessions" then
								return sessions_body()
							end
							return services_body()
						end, { w_full = true }),
					},
				},
			},
		}
	end)
end
