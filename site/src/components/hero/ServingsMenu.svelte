<script lang="ts">
	import { tick } from 'svelte';
	import { nextIndex } from '../../lib/arrowKeys';
	import { servingCounts, servingsLabel } from '../../lib/servings';
	import ChevronIcon from '../icons/ChevronIcon.svelte';

	interface Props {
		servings: number;
	}

	let { servings = $bindable() }: Props = $props();
	let isOpen = $state(false);
	let root: HTMLDivElement;
	let toggle: HTMLButtonElement;
	let menu = $state<HTMLDivElement>();

	const items = () => [...root.querySelectorAll<HTMLButtonElement>('[role=menuitemradio]')];

	const handleToggle = async () => {
		isOpen = !isOpen;
		await tick();
		items()[servingCounts.indexOf(servings)]?.focus({ preventScroll: true });
		menu?.scrollIntoView({ block: 'nearest' });
	};

	const handleSelect = (option: number) => {
		servings = option;
		isOpen = false;
		toggle.focus();
	};

	const handleKeyDown = (event: KeyboardEvent) => {
		if (!isOpen) return;
		if (event.key === 'Escape') {
			isOpen = false;
			toggle.focus();
			return;
		}
		const buttons = items();
		const index = buttons.findIndex((button) => button === document.activeElement);
		const next = nextIndex(event, index, buttons.length);
		if (next === null) return;
		event.preventDefault();
		buttons[next].focus();
	};

	//! Safari doesn't focus a clicked button, so relatedTarget is null for clicks inside the menu too
	const handleFocusOut = ({ relatedTarget }: FocusEvent) => {
		if (relatedTarget instanceof Node && !root.contains(relatedTarget)) isOpen = false;
	};

	const handlePointerDown = ({ target }: PointerEvent) => {
		if (target instanceof Node && !root.contains(target)) isOpen = false;
	};
</script>

<svelte:window onpointerdown={handlePointerDown} />

<div
	bind:this={root}
	class="relative"
	role="presentation"
	onkeydown={handleKeyDown}
	onfocusout={handleFocusOut}
>
	<button
		bind:this={toggle}
		type="button"
		class="ghost font-semibold [&_svg]:w-3"
		aria-haspopup="menu"
		aria-expanded={isOpen}
		onclick={handleToggle}
	>
		{servingsLabel(servings)}
		<ChevronIcon />
	</button>
	{#if isOpen}
		<div
			bind:this={menu}
			class="absolute top-[2.6rem] left-0 z-7 animate-pop scroll-mb-4 rounded-[5px_14px_14px_14px] bg-cream p-[0.35rem] text-ink shadow-[0_10px_34px_rgb(20_30_24/0.24)] ink-focus"
			role="menu"
			aria-label="Servings"
		>
			{#each servingCounts as option (option)}
				<button
					type="button"
					class={[
						'block w-full leaf-xs px-[0.9rem] py-[0.35rem] text-left font-normal whitespace-nowrap',
						option === servings ? 'bg-[#b9c49c] font-semibold' : 'hover:bg-ink/9'
					]}
					role="menuitemradio"
					aria-checked={option === servings}
					tabindex="-1"
					onclick={() => handleSelect(option)}
				>
					{servingsLabel(option)}
				</button>
			{/each}
		</div>
	{/if}
</div>
