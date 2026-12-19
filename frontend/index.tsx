import {
	definePlugin,
	DialogBodyText,
	DialogButton,
	DialogButtonPrimary,
	DialogControlsSection,
	DialogHeader,
	DialogSubHeader,
	Field,
	Millennium,
	TextField,
	Toggle,
	usePluginConfig,
} from 'millennium';
import { useEffect, useState } from 'react';

type ApiConfig = {
	name: string;
	url: string;
	api_key: string;
	enabled: boolean;
};

const SettingsContent = () => {
	const [apiList, saveApiList] = usePluginConfig<ApiConfig[]>('api_list');
	const [accelaLocation, saveAccelaLocation] = usePluginConfig<string>('accela_location');
	const [draft, setDraft] = useState<ApiConfig[]>([]);
	const [accelaDraft, setAccelaDraft] = useState('');
	const [saving, setSaving] = useState(false);
	const [message, setMessage] = useState('');

	useEffect(() => {
		if (apiList !== undefined) {
			setDraft(Array.isArray(apiList) ? apiList.map((api) => ({ ...api })) : []);
		}
	}, [apiList]);

	useEffect(() => {
		if (accelaLocation !== undefined) {
			setAccelaDraft(accelaLocation);
		}
	}, [accelaLocation]);

	const updateApi = (index: number, patch: Partial<ApiConfig>) => {
		setDraft((current) =>
			current.map((api, currentIndex) =>
				currentIndex === index ? { ...api, ...patch } : api,
			),
		);
	};

	const addApi = () => {
		setDraft((current) => [
			...current,
			{ name: '', url: '', api_key: '', enabled: true },
		]);
	};

	const removeApi = (index: number) => {
		setDraft((current) => current.filter((_, currentIndex) => currentIndex !== index));
	};

	const save = async () => {
		setSaving(true);
		setMessage('');

		try {
			const cleaned = draft
				.map((api) => ({
					name: api.name.trim(),
					url: api.url.trim(),
					api_key: api.api_key.trim(),
					enabled: api.enabled !== false,
				}))
				.filter((api) => api.name.length > 0 && /^https?:\/\//i.test(api.url));

			await saveApiList(cleaned);
			await saveAccelaLocation(accelaDraft.trim());
			setMessage('Settings saved.');
		} catch (error) {
			setMessage('Could not save settings: ' + String(error));
		} finally {
			setSaving(false);
		}
	};

	const ready = apiList !== undefined && accelaLocation !== undefined;

	return (
		<div style={{ padding: '20px', maxWidth: '900px' }}>
			<DialogHeader>Cyberia</DialogHeader>
			<DialogBodyText>
				Manage the download API endpoints used by the Enter Cyberia button.
				Each enabled endpoint is tried in order until a valid ZIP archive is returned.
			</DialogBodyText>

			<DialogSubHeader>API configuration</DialogSubHeader>
			{!ready ? (
				<DialogBodyText>Loading Cyberia settings…</DialogBodyText>
			) : (
				<>
					{draft.map((api, index) => (
						<div
							key={index}
							style={{
								padding: '14px',
								marginBottom: '12px',
								border: '1px solid rgba(255,255,255,0.12)',
								borderRadius: '4px',
							}}
						>
							<div
								style={{
									display: 'flex',
									alignItems: 'center',
									justifyContent: 'space-between',
									marginBottom: '10px',
								}}
							>
								<strong>API {index + 1}</strong>
								<DialogButton onClick={() => removeApi(index)}>Remove</DialogButton>
							</div>

							<Field label="Name" bottomSeparator="none">
								<TextField
									value={api.name}
									placeholder="API name"
									onChange={(event) => updateApi(index, { name: event.target.value })}
								/>
							</Field>

							<Field
								label="URL template"
								description="Use the <appid> placeholder where the Steam app ID belongs."
								bottomSeparator="none"
							>
								<TextField
									value={api.url}
									placeholder="https://api.example.com/manifest/<appid>"
									onChange={(event) => updateApi(index, { url: event.target.value })}
								/>
							</Field>

							<Field label="API key" bottomSeparator="none">
								<TextField
									value={api.api_key}
									bIsPassword
									placeholder="Optional bearer token"
									onChange={(event) => updateApi(index, { api_key: event.target.value })}
								/>
							</Field>

							<Field label="Enabled" bottomSeparator="none">
								<Toggle
									value={api.enabled}
									onChange={(enabled) => updateApi(index, { enabled })}
								/>
							</Field>
						</div>
					))}

					<DialogControlsSection>
						<DialogButton onClick={addApi}>Add API</DialogButton>
					</DialogControlsSection>

					<DialogSubHeader>ACCELA</DialogSubHeader>
					<DialogBodyText>
						Leave this empty to let Cyberia search the usual installation locations.
						On Windows, provide the path to ACCELA.exe when automatic detection fails.
					</DialogBodyText>
					<Field label="ACCELA executable path" bottomSeparator="none">
						<TextField
							value={accelaDraft}
							placeholder="Path to ACCELA or run.sh"
							onChange={(event) => setAccelaDraft(event.target.value)}
						/>
					</Field>

					<DialogControlsSection>
						<DialogButtonPrimary disabled={saving} onClick={save}>
							{saving ? 'Saving…' : 'Save settings'}
						</DialogButtonPrimary>
					</DialogControlsSection>
				</>
			)}

			{message && (
				<div style={{ marginTop: '12px', opacity: 0.85 }}>
					{message}
				</div>
			)}
		</div>
	);
};

/** @ffi */
export async function openSettings(): Promise<boolean> {
	await Millennium.openQuickAccess({ plugin: 'cyberia' });
	return true;
}

export default definePlugin(() => ({
	title: 'Cyberia',
	icon: (
		<div
			style={{
				width: '28px',
				height: '28px',
				border: '2px solid #c06c84',
				borderRadius: '4px',
				color: '#c06c84',
				display: 'flex',
				alignItems: 'center',
				justifyContent: 'center',
				fontWeight: 800,
			}}
		>
			C
		</div>
	),
	content: <SettingsContent />,
}));
