<script lang="ts">
	import { copyText } from '../../lib/copyText';
	import CheckIcon from '../icons/CheckIcon.svelte';
	import CopyIcon from '../icons/CopyIcon.svelte';
	import CrossIcon from '../icons/CrossIcon.svelte';

	interface Props {
		text: string;
		label: string;
		isIconOnly?: boolean;
		isQuiet?: boolean;
		class?: string;
	}

	let { text, label, isIconOnly = false, isQuiet = false, class: className = '' }: Props = $props();
	let result = $state<'copied' | 'failed' | null>(null);

	const message = $derived(
		result === 'copied' ? 'Copied' : result === 'failed' ? "Couldn't copy" : ''
	);

	const handleCopy = async () => {
		if (result) return;
		result = (await copyText(text)) ? 'copied' : 'failed';
		setTimeout(() => (result = null), 1000);
	};
</script>

<button
	type="button"
	class={[
		isIconOnly
			? 'round-button [&_svg]:w-4.5'
			: isQuiet
				? 'ghost justify-center text-[0.95rem]'
				: 'solid-button',
		className
	]}
	aria-label={isIconOnly ? label : undefined}
	onclick={handleCopy}
>
	{#if !isIconOnly}
		{message || label}
	{:else if result === 'copied'}
		<CheckIcon />
	{:else if result === 'failed'}
		<CrossIcon />
	{:else}
		<CopyIcon />
	{/if}
</button>
<span class="sr-only" role="status">{message}</span>
