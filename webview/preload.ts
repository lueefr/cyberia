type CyberiaState = {
	status?: string;
	currentApi?: string;
	bytesRead?: number;
	totalBytes?: number;
	error?: string;
};

type CyberiaResult = {
	success?: boolean;
	error?: string;
	state?: CyberiaState;
};

let activeAppId: number | null = null;
let activeTimer: number | null = null;
let activeOverlay: HTMLDivElement | null = null;
let polling = false;
let lastUrl = window.location.href;
let fontLoaded = false;

function appIdFromUrl(): number | null {
	const match = window.location.pathname.match(/\/app\/(\d+)/);
	if (!match) return null;

	const appId = Number(match[1]);
	return Number.isSafeInteger(appId) && appId > 0 ? appId : null;
}

function log(message: string): void {
	try {
		void backend.log(String(message));
	} catch (error) {
		console.warn('[Cyberia]', message, error);
	}
}

function parseResult(value: unknown): CyberiaResult {
	if (typeof value === 'string') {
		return JSON.parse(value) as CyberiaResult;
	}

	return (value || {}) as CyberiaResult;
}

function ensureStyles(): void {
	if (document.getElementById('cyberia-styles')) return;

	const style = document.createElement('style');
	style.id = 'cyberia-styles';
	style.textContent = [
		'.cyberia-button{margin-left:6px!important;font-family:TrixieCyrG,monospace!important;font-weight:bold!important;background:#000!important;color:#c06c84!important;border:1px solid #c06c84!important;}',
		'.cyberia-button:hover{background:#c06c84!important;color:#000!important;}',
		'.cyberia-overlay{position:fixed;inset:0;background:rgba(0,0,0,.78);backdrop-filter:blur(8px);z-index:999999;display:flex;align-items:center;justify-content:center;}',
		'.cyberia-modal{box-sizing:border-box;background:#000;color:#c06c84;border:2px solid #c06c84;min-width:360px;width:min(560px,90vw);padding:28px 32px;box-shadow:0 20px 60px rgba(0,0,0,.8),0 0 0 1px rgba(192,108,132,.3);font-family:TrixieCyrG,monospace;font-weight:bold;}',
		'.cyberia-title{font-size:22px;margin-bottom:16px;color:#c06c84;}',
		'.cyberia-status{font-size:14px;line-height:1.5;margin-bottom:16px;overflow-wrap:anywhere;}',
		'.cyberia-progress-wrap{background:rgba(192,108,132,.2);height:12px;overflow:hidden;border:1px solid rgba(192,108,132,.5);display:none;}',
		'.cyberia-progress-bar{height:100%;width:0;background:#c06c84;transition:width .15s linear;box-shadow:0 0 10px rgba(192,108,132,.5);}',
		'.cyberia-percent{text-align:right;margin-top:8px;font-size:12px;display:none;}',
		'.cyberia-actions{margin-top:18px;display:flex;gap:8px;justify-content:flex-end;}',
		'.cyberia-action{cursor:pointer;background:#000;border:2px solid #c06c84;color:#c06c84;font-family:TrixieCyrG,monospace;font-weight:bold;padding:7px 14px;}',
		'.cyberia-action:hover{background:#c06c84;color:#000;}',
		'.cyberia-action[disabled]{opacity:.5;cursor:not-allowed;}',
	].join('\n');

	document.head.appendChild(style);

	if (!fontLoaded) {
		fontLoaded = true;
		backend.getFontBase64()
			.then((encoded: string) => {
				if (!encoded) return;
				const fontStyle = document.createElement('style');
				fontStyle.textContent =
					'@font-face{font-family:"TrixieCyrG";src:url("data:font/ttf;base64,' +
					encoded +
					'") format("truetype");font-weight:normal;font-style:normal;}';
				document.head.appendChild(fontStyle);
			})
			.catch((error: unknown) => log('Could not load bundled font: ' + String(error)));
	}
}

function makeAction(label: string, className = 'cyberia-action'): HTMLButtonElement {
	const button = document.createElement('button');
	button.type = 'button';
	button.className = className;
	button.textContent = label;
	return button;
}

function closeOverlay(): void {
	if (activeOverlay) {
		activeOverlay.remove();
		activeOverlay = null;
	}
}

function updateOverlay(state: CyberiaState): void {
	if (!activeOverlay) return;

	const title = activeOverlay.querySelector<HTMLElement>('.cyberia-title');
	const status = activeOverlay.querySelector<HTMLElement>('.cyberia-status');
	const progressWrap = activeOverlay.querySelector<HTMLElement>('.cyberia-progress-wrap');
	const progressBar = activeOverlay.querySelector<HTMLElement>('.cyberia-progress-bar');
	const percentLabel = activeOverlay.querySelector<HTMLElement>('.cyberia-percent');
	const cancelButton = activeOverlay.querySelector<HTMLButtonElement>('.cyberia-cancel');
	const closeButton = activeOverlay.querySelector<HTMLButtonElement>('.cyberia-close');

	if (!title || !status || !progressWrap || !progressBar || !percentLabel) return;

	if (state.currentApi) {
		title.textContent = 'I feel accelerated. — ' + state.currentApi;
	}

	switch (state.status) {
		case 'queued':
		case 'checking':
			status.textContent = 'Checking availability at ' + (state.currentApi || 'the configured APIs') + '…';
			break;
		case 'downloading':
			status.textContent = 'Downloading package from ' + (state.currentApi || 'API') + '…';
			break;
		case 'processing':
			status.textContent = 'Validating downloaded package…';
			break;
		case 'installing':
			status.textContent = 'Installing with ACCELA…';
			break;
		case 'done':
			status.textContent = 'What are you scared of? Just try it for a little bit.';
			break;
		case 'cancelled':
			status.textContent = 'Cancelled.';
			break;
		case 'failed':
			status.textContent = 'Failed: ' + (state.error || 'Unknown error');
			break;
		default:
			status.textContent = 'Working…';
			break;
	}

	if (state.status === 'downloading') {
		const total = Number(state.totalBytes || 0);
		const read = Number(state.bytesRead || 0);
		const percentage = total > 0 ? Math.max(0, Math.min(100, Math.floor((read / total) * 100))) : 0;
		progressWrap.style.display = 'block';
		percentLabel.style.display = 'block';
		progressBar.style.width = percentage + '%';
		percentLabel.textContent = percentage + '%';
		if (cancelButton) cancelButton.style.display = '';
		return;
	}

	if (state.status === 'done') {
		progressWrap.style.display = 'block';
		percentLabel.style.display = 'block';
		progressBar.style.width = '100%';
		percentLabel.textContent = '100%';
	}

	if (state.status === 'failed' || state.status === 'cancelled' || state.status === 'done') {
		if (cancelButton) cancelButton.style.display = 'none';
		if (closeButton) closeButton.textContent = 'Close';
		if (state.status !== 'done') {
			progressWrap.style.display = 'none';
			percentLabel.style.display = 'none';
		}
	}
}

function showOverlay(): void {
	if (activeOverlay) {
		activeOverlay.remove();
	}

	ensureStyles();

	const overlay = document.createElement('div');
	overlay.className = 'cyberia-overlay';

	const modal = document.createElement('div');
	modal.className = 'cyberia-modal';

	const title = document.createElement('div');
	title.className = 'cyberia-title';
	title.textContent = 'I feel accelerated.';

	const status = document.createElement('div');
	status.className = 'cyberia-status';
	status.textContent = 'Starting…';

	const progressWrap = document.createElement('div');
	progressWrap.className = 'cyberia-progress-wrap';

	const progressBar = document.createElement('div');
	progressBar.className = 'cyberia-progress-bar';
	progressWrap.appendChild(progressBar);

	const percent = document.createElement('div');
	percent.className = 'cyberia-percent';
	percent.textContent = '0%';

	const actions = document.createElement('div');
	actions.className = 'cyberia-actions';

	const cancelButton = makeAction('Cancel');
	cancelButton.classList.add('cyberia-cancel');
	cancelButton.style.display = 'none';
	cancelButton.addEventListener('click', () => {
		void cancelOperation();
	});

	const closeButton = makeAction('Hide');
	closeButton.classList.add('cyberia-close');
	closeButton.addEventListener('click', () => closeOverlay());

	actions.append(cancelButton, closeButton);
	modal.append(title, status, progressWrap, percent, actions);
	overlay.appendChild(modal);
	document.body.appendChild(overlay);

	activeOverlay = overlay;
}

function finishPolling(): void {
	if (activeTimer !== null) {
		window.clearInterval(activeTimer);
		activeTimer = null;
	}
	polling = false;
	activeAppId = null;
}

async function cancelOperation(): Promise<void> {
	if (activeAppId === null) return;

	const appId = activeAppId;
	try {
		parseResult(await backend.cancelAddViaCyberia(appId));
	} catch (error) {
		log('Cancellation request failed: ' + String(error));
	}

	updateOverlay({ status: 'cancelled' });
	finishPolling();
}

async function refreshStatus(appId: number): Promise<void> {
	if (polling) return;
	polling = true;

	try {
		const payload = parseResult(await backend.getAddViaCyberiaStatus(appId));
		const state = payload.state || {};
		updateOverlay(state);

		if (state.status === 'done') {
			finishPolling();
			const button = document.querySelector('.cyberia-enter');
			if (button) button.remove();
		} else if (state.status === 'failed' || state.status === 'cancelled') {
			finishPolling();
		}
	} catch (error) {
		log('Could not read operation status: ' + String(error));
	} finally {
		polling = false;
	}
}

async function beginDownload(appId: number): Promise<void> {
	if (activeAppId !== null) {
		if (activeAppId === appId) {
			showOverlay();
			void refreshStatus(appId);
		}
		return;
	}

	activeAppId = appId;
	showOverlay();

	try {
		const payload = parseResult(await backend.startAddViaCyberia(appId));
		if (!payload.success) {
			throw new Error(payload.error || 'Could not start the operation');
		}

		activeTimer = window.setInterval(() => {
			void refreshStatus(appId);
		}, 500);
		await refreshStatus(appId);
	} catch (error) {
		updateOverlay({ status: 'failed', error: String(error) });
		finishPolling();
		log('Could not start Cyberia: ' + String(error));
	}
}

function addCyberiaButtons(): void {
	const appId = appIdFromUrl();
	if (appId === null) return;

	ensureStyles();

	const container =
		document.querySelector<HTMLElement>('.steamdb-buttons') ||
		document.querySelector<HTMLElement>('[data-steamdb-buttons]') ||
		document.querySelector<HTMLElement>('.apphub_OtherSiteInfo');

	if (!container || container.querySelector('.cyberia-enter')) return;

	const reference = container.querySelector<HTMLAnchorElement>('a');
	const enterButton = document.createElement('a');
	enterButton.href = '#';
	enterButton.className = (reference?.className || 'btnv6_blue_hoverfade btn_medium') + ' cyberia-button cyberia-enter';
	enterButton.title = 'Enter Cyberia';
	enterButton.setAttribute('data-tooltip-text', 'Enter Cyberia');

	const enterLabel = document.createElement('span');
	enterLabel.textContent = 'Enter Cyberia';
	enterButton.appendChild(enterLabel);
	enterButton.addEventListener('click', (event) => {
		event.preventDefault();
		void beginDownload(appId);
	});

	const settingsButton = document.createElement('a');
	settingsButton.href = '#';
	settingsButton.className = (reference?.className || 'btnv6_blue_hoverfade btn_medium') + ' cyberia-button cyberia-settings';
	settingsButton.title = 'Settings';
	settingsButton.setAttribute('data-tooltip-text', 'Settings');
	settingsButton.style.marginLeft = '6px';

	const settingsLabel = document.createElement('span');
	settingsLabel.textContent = 'Settings';
	settingsButton.appendChild(settingsLabel);
	settingsButton.addEventListener('click', (event) => {
		event.preventDefault();
		frontend.openSettings().catch((error: unknown) => {
			log('Could not open Cyberia settings: ' + String(error));
		});
	});

	if (reference && reference.after) {
		reference.after(enterButton);
		enterButton.after(settingsButton);
	} else {
		container.append(enterButton, settingsButton);
	}

	log('Cyberia buttons inserted for app ' + appId);
}

function checkNavigation(): void {
	if (lastUrl !== window.location.href) {
		lastUrl = window.location.href;
		document.querySelectorAll('.cyberia-enter, .cyberia-settings').forEach((button) => button.remove());
	}

	addCyberiaButtons();
}

function initialize(): void {
	ensureStyles();
	addCyberiaButtons();

	const observer = new MutationObserver(() => addCyberiaButtons());
	observer.observe(document.documentElement, { childList: true, subtree: true });

	window.setInterval(checkNavigation, 600);
	window.addEventListener('popstate', checkNavigation);
}

if (document.readyState === 'loading') {
	document.addEventListener('DOMContentLoaded', initialize, { once: true });
} else {
	initialize();
}
