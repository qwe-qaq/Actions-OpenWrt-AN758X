'use strict';
'require view';
'require form';
'require rpc';
'require ui';
'require uci';

var callStatus = rpc.declare({ object: 'xxeasymesh', method: 'status', expect: {} });
var callTicket = rpc.declare({ object: 'xxeasymesh', method: 'ticket', expect: {} });
var callLogs = rpc.declare({ object: 'xxeasymesh', method: 'logs', expect: {} });
var callRollback = rpc.declare({ object: 'xxeasymesh', method: 'rollback', expect: {} });
var callRestart = rpc.declare({ object: 'xxeasymesh', method: 'restart', expect: {} });
var callJoinAgent = rpc.declare({
	object: 'xxeasymesh',
	method: 'join_agent',
	params: ['uplink', 'controller_url', 'mgmt_ip', 'gateway'],
	expect: {}
});

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('xxeasymesh'),
			callStatus().catch(function() { return {}; }),
			callLogs().catch(function() { return { logs: '' }; })
		]);
	},

	render: function(data) {
		var st = data[1] || {};
		var logsText = (data[2] && data[2].logs) ? data[2].logs : _('暂无服务日志');
		var running = !!st.running;
		var health = st.health || {};
		var port = st.port || uci.get('xxeasymesh', 'main', 'web_port') || '17890';
		var proxyMode = uci.get('xxeasymesh', 'main', 'proxy_mode') || 'none';
		var basePath = uci.get('xxeasymesh', 'main', 'base_path') || '/xxeasymesh';

		var openConsole = function() {
			callTicket().then(function(res) {
				var q = (res && res.ticket) ? ('?ticket=' + encodeURIComponent(res.ticket)) : '';
				var url;
				if (proxyMode === 'external_prefix') {
					url = window.location.protocol + '//' + window.location.host + basePath + '/' + q;
				} else if (proxyMode === 'uhttpd_cgi') {
					url = window.location.protocol + '//' + window.location.host + '/cgi-bin/xxeasymesh-proxy/' + q;
				} else {
					url = window.location.protocol + '//' + window.location.hostname + ':' + port + '/' + q;
				}
				window.open(url, '_blank');
			}).catch(function() {
				window.open(window.location.protocol + '//' + window.location.hostname + ':' + port + '/', '_blank');
			});
		};

		var doRollback = function() {
			if (!confirm(_('确认立即恢复上次保存的安全 UCI 快照？'))) return;
			callRollback().then(function(res) {
				ui.addNotification(null, E('p', res.error ? ('回滚失败: ' + res.error) : '已成功恢复安全快照'), 'info');
			});
		};

		var doRestart = function() {
			if (!confirm(_('确认重启 xxeasymeshd 服务？控制台会短暂断开，约 3-5 秒后恢复。'))) return;
			callRestart().then(function() {
				ui.addNotification(null, E('p', 'xxeasymeshd 服务重启中，页面稍后刷新'), 'info');
				window.setTimeout(function() { window.location.reload(); }, 4000);
			}).catch(function(err) {
				ui.addNotification(null, E('p', '重启失败: ' + err.message), 'error');
			});
		};

		var banner = E('div', { 'class': 'cbi-section', 'style': 'padding:14px 18px;' }, [
			E('div', { 'style': 'display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:12px;' }, [
				E('div', {}, [
					E('h3', { 'style': 'margin:0 0 6px 0;' }, [
						'XxEasyMesh ',
						E('span', {
							'style': 'font-size:12px;padding:2px 8px;border-radius:10px;margin-left:6px;color:#fff;background:' + (running ? '#16a34a' : '#dc2626')
						}, running ? _('运行中') : _('已停止'))
					]),
					E('div', { 'style': 'color:#64748b;font-size:13px;' },
						'角色: ' + (health.role || '-') +
						' · 节点: ' + (health.node_count || 0) +
						' · 终端: ' + (health.client_count || 0) +
						' · VmRSS: ' + (st.rss_kb ? (st.rss_kb / 1024).toFixed(2) + ' MB' : '-')),
					E('div', { 'style': 'color:#94a3b8;font-size:12px;margin-top:4px;' },
						_('提示：若第三方 LuCI 主题出现模板编译异常，请切换 argon/bootstrap 主题，或直接访问 http://<路由IP>:' + port + '/'))
				]),
				E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap;' }, [
					E('button', { 'class': 'btn cbi-button-action', 'click': openConsole }, _('打开 XxEasyMesh 控制台 (:' + port + ')')),
					E('button', { 'class': 'btn cbi-button-action', 'click': doRestart }, _('重启 xxeasymeshd 服务')),
					E('button', { 'class': 'btn cbi-button-negative', 'click': doRollback }, _('恢复上次安全快照'))
				])
			])
		]);

		// M4.2: Transparent AP + Lightweight Agent one-click join card.
		// Keep this as a collapsed advanced action below the normal settings;
		// it rewrites network/dhcp and is not part of everyday configuration.
		var uplinkInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': 'lan1', 'placeholder': 'lan1' });
		var ctrlInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': uci.get('xxeasymesh', 'main', 'controller_url') || 'http://192.168.1.1:17890/', 'placeholder': 'http://192.168.1.1:17890/' });
		var ipInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': '', 'placeholder': '留空自动从主控 DHCP 获取（推荐）' });
		var gwInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': '', 'placeholder': '仅静态 IP 时填写，如 192.168.1.1' });

		var doJoinAgent = function() {
			var up = (uplinkInput.value || 'lan1').trim();
			var cu = (ctrlInput.value || '').trim();
			var mip = (ipInput.value || '').trim();
			var gw = (gwInput.value || '').trim();
			if (!confirm(_('确认将本机改造为透明 AP 并作为轻节点加入主控？\n\n将会自动：\n1. 备份 /etc/config/{network,dhcp,xxeasymesh}\n2. 将 ' + up + ' 桥接入 br-lan 并停用其 WAN 口\n3. 关闭本机 LAN DHCP（由主控统一分配同网段 IP）\n4. 切换 xxeasymesh 为轻节点 agent 模式\n\n操作后本机 IP 可能变为主控网段新地址。'))) {
				return;
			}
			callJoinAgent(up, cu, mip, gw).then(function(res) {
				if (res && res.error) {
					ui.addNotification(null, E('p', '轻节点加入失败: ' + res.error), 'error');
				} else {
					ui.addNotification(null, E('p', '已调度透明 AP + 轻节点改造（上联口 ' + up + '）。约 5 秒后请前往主控控制台查看节点上线状态。'), 'info');
				}
			}).catch(function(err) {
				ui.addNotification(null, E('p', '请求失败: ' + err.message), 'error');
			});
		};

		var joinCard = E('details', { 'class': 'cbi-section', 'style': 'padding:14px 18px;' }, [
			E('summary', { 'style': 'cursor:pointer;font-weight:600;font-size:15px;' }, _('高级操作：以轻节点加入（透明 AP 模式）')),
			E('p', { 'style': 'color:#64748b;font-size:12px;margin:10px 0 12px 0;' },
				_('仅在首次把本机改造成主控 LAN 下的透明漫游 AP 时使用。日常配置请用上方“基础设置”；只把运行角色改为 agent 不会关闭子节点 DHCP 或桥接上联口。')),
			E('div', { 'style': 'display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:10px;margin-bottom:12px;' }, [
				E('label', {}, [E('div', { 'style': 'font-size:12px;margin-bottom:4px;' }, _('有线上联口 (如 lan1 / wan)')), uplinkInput]),
				E('label', {}, [E('div', { 'style': 'font-size:12px;margin-bottom:4px;' }, _('主控控制台地址')), ctrlInput]),
				E('label', {}, [E('div', { 'style': 'font-size:12px;margin-bottom:4px;' }, _('管理 IP (留空走主控 DHCP)')), ipInput]),
				E('label', {}, [E('div', { 'style': 'font-size:12px;margin-bottom:4px;' }, _('网关 (仅静态 IP 需要)')), gwInput])
			]),
			E('button', { 'class': 'btn cbi-button-apply', 'click': doJoinAgent }, _('一键切换透明 AP 并以轻节点加入'))
		]);

		var m = new form.Map('xxeasymesh', _('XxEasyMesh 服务入口'),
			_('复杂拓扑、Wi-Fi 期望态模板、本机主控 Wi-Fi 下发、在线终端列表与 1905.1 协议实验室请点击上方按钮进入独立 Web 控制台。'));

		var s = m.section(form.NamedSection, 'main', 'global', _('基础设置'));
		s.anonymous = false;

		var o;
		o = s.option(form.Flag, 'enabled', _('启用 XxEasyMesh'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'role', _('运行角色'));
		o.value('auto', _('自动探测 (auto)'));
		o.value('controller', _('主控路由 (controller)'));
		o.value('controller_headless', _('纯有线无 Wi-Fi 主控 (controller_headless)'));
		o.value('agent', _('轻量子节点 (agent, <10MB 内存)'));
		o.default = 'auto';

		o = s.option(form.Value, 'web_port', _('Web 控制台端口'));
		o.datatype = 'port';
		o.default = '17890';

		o = s.option(form.Value, 'web_bind', _('监听地址'));
		o.default = '0.0.0.0';

		o = s.option(form.Value, 'bridge', _('LAN 网桥名'));
		o.default = 'br-lan';

		o = s.option(form.Value, 'ifaces', _('显式绑定接口 (可选，逗号分隔，如 lan1)'));
		o.placeholder = '留空则自动探测 br-lan 下全部成员口';

		o = s.option(form.Value, 'controller_url', _('主控地址 (仅 agent 302 跳转)'));
		o.placeholder = 'http://192.168.1.1:17890/';

		o = s.option(form.ListValue, 'proxy_mode', _('同源反向代理模式 (可选)'));
		o.value('none', _('关闭 — 直连 :17890（推荐，原生 WebSocket）'));
		o.value('external_prefix', _('外部 Nginx / Lucky 反代前缀 (/xxeasymesh)'));
		o.value('uhttpd_cgi', _('uhttpd 轻量 CGI 桥接（仅 REST + 2s 轮询降级）'));
		o.default = 'none';

		o = s.option(form.Value, 'base_path', _('反代路径前缀'));
		o.default = '/xxeasymesh';
		o.depends('proxy_mode', 'external_prefix');

		return m.render().then(function(mapEl) {
			var logBox = E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('最近服务日志 (xxeasymeshd)')),
				E('pre', { 'style': 'max-height:240px;overflow:auto;background:#0f172a;color:#cbd5e1;padding:10px;border-radius:8px;font-size:12px;' }, logsText)
			]);
			return E('div', {}, [banner, mapEl, joinCard, logBox]);
		});
	}
});
