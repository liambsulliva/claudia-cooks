<script lang="ts">
	import { type Snippet } from 'svelte';
	import CheckIcon from '../icons/CheckIcon.svelte';
	import CrossIcon from '../icons/CrossIcon.svelte';
	import SpriteIcon from './SpriteIcon.svelte';

	interface Props {
		children: Snippet;
		icon?: string;
		step?: number;
		change?: 'added' | 'removed';
		onAnswer?: (isAccepted: boolean) => void;
	}

	let { children, icon, step, change, onAnswer }: Props = $props();

	const answers = [
		{ isAccepted: true, label: 'Accept change', color: 'text-accept', Icon: CheckIcon },
		{ isAccepted: false, label: 'Reject change', color: 'text-reject', Icon: CrossIcon }
	];
</script>

<li
	class={[
		'-mx-2 flex items-start gap-[0.55rem] leaf-xs px-2 xs:py-[0.16rem]',
		change === 'added' && 'bg-added text-accept',
		change === 'removed' && 'bg-removed text-reject'
	]}
>
	{#if icon}<SpriteIcon name={icon} class="mt-[0.28em]" />{/if}
	{#if step}
		<span
			class={[
				'mt-[0.2em] h-[1.3em] min-w-[1.3em] flex-none rounded-[3px_8px] px-[0.2em] text-center text-[0.9em] leading-[1.3em] font-semibold text-ink tabular-nums',
				change === 'removed' ? 'invisible' : 'bg-(--step-tile)'
			]}
		>
			{step}
		</span>
	{/if}
	<span class={['min-w-0 flex-1', change === 'removed' && 'line-through']}>
		{#if change}<span class="sr-only">{change === 'added' ? 'Suggested:' : 'Removed:'}</span>{/if}
		{@render children()}
	</span>
	{#if onAnswer}
		<span class="ml-auto flex flex-none gap-[0.15rem]">
			{#each answers as { isAccepted, label, color, Icon } (label)}
				<button
					type="button"
					class={[
						'grid size-[2.1rem] squish place-items-center leaf-xs hover:bg-ink/12 sm:size-7 [&_svg]:w-3.5',
						color
					]}
					aria-label={label}
					onclick={() => onAnswer(isAccepted)}
				>
					<Icon />
				</button>
			{/each}
		</span>
	{/if}
</li>
