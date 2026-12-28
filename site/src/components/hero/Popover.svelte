<script lang="ts">
	import { onMount, type Snippet } from 'svelte';

	interface Props {
		anchor: HTMLElement;
		title: string;
		children: Snippet;
		onClose: () => void;
	}

	let { anchor, title, children, onClose }: Props = $props();
	let panel: HTMLDivElement;
	let left = $state(0);
	let top = $state(0);

	const place = () => {
		const host = panel.offsetParent?.getBoundingClientRect();
		if (!host) return;
		const chip = anchor.getBoundingClientRect();
		left = Math.max(8, Math.min(chip.left - host.left, host.width - panel.offsetWidth - 8));
		top = chip.bottom - host.top + 8;
	};

	const handlePointerDown = ({ target }: PointerEvent) => {
		if (target instanceof Node && !panel.contains(target) && !anchor.contains(target)) onClose();
	};

	const handleKeyDown = ({ key }: KeyboardEvent) => {
		if (key !== 'Escape') return;
		anchor.focus({ preventScroll: true });
		onClose();
	};

	const handleFocusOut = ({ relatedTarget }: FocusEvent) => {
		if (!(relatedTarget instanceof Node) || relatedTarget === anchor) return;
		if (!panel.contains(relatedTarget)) onClose();
	};

	onMount(() => {
		place();
		panel.focus({ preventScroll: true });
	});
</script>

<svelte:window onresize={place} onkeydown={handleKeyDown} onpointerdown={handlePointerDown} />

<div
	bind:this={panel}
	class="absolute z-6 w-[min(18rem,calc(100%-1rem))] origin-top-left animate-pop rounded-[10px_24px_24px_24px] bg-cream px-[1.15rem] py-4 text-[0.95rem] text-ink shadow-[0_10px_34px_rgb(20_30_24/0.24)] outline-none ink-focus"
	style:left={`${left}px`}
	style:top={`${top}px`}
	role="dialog"
	aria-label={title}
	tabindex="-1"
	onfocusout={handleFocusOut}
>
	<p class="serif text-[1.3rem]" aria-hidden="true">{title}</p>
	{@render children()}
</div>
