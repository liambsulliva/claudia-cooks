<script lang="ts">
	import { foodColors } from '../../data/colors';
	import { dishList } from '../../data/dishes';
	import { nextIndex } from '../../lib/arrowKeys';
	import SpriteIcon from '../ui/SpriteIcon.svelte';

	interface Props {
		photos: { src: string; srcset: string }[];
	}

	let { photos }: Props = $props();
	let selected = $state(0);
	let hasTouchedTabs = $state(false);
	let tabs: HTMLButtonElement[] = [];
	const dish = $derived(dishList[selected]);

	const handleKeyDown = (event: KeyboardEvent) => {
		const next = nextIndex(event.key, selected, dishList.length);
		if (next === null) return;
		event.preventDefault();
		selected = next;
		tabs[next].focus();
	};
</script>

<div
	class="mt-8 grid grid-cols-2 gap-[0.65rem] sm:grid-cols-3 sm:gap-[0.8rem] lg:grid-cols-6"
	role="tablist"
	aria-label="Kind of dish"
	tabindex="-1"
	onkeydown={handleKeyDown}
	onpointerenter={() => (hasTouchedTabs = true)}
	onfocusin={() => (hasTouchedTabs = true)}
>
	{#each dishList as { id, label, icon, color, hill }, index (id)}
		<button
			bind:this={tabs[index]}
			type="button"
			class={[
				'group relative isolate flex h-[7.6rem] squish flex-col justify-between overflow-hidden rounded-[8px_26px_26px_26px] px-[1.1rem] py-4 text-left text-ink sm:h-[9.5rem]',
				index === selected && 'shadow-[0_0_0_3px_var(--color-page),0_0_0_6px_var(--dish)]'
			]}
			style:background={color}
			style:--dish={color}
			id={`dish-${id}`}
			role="tab"
			aria-selected={index === selected}
			aria-controls="dish-panel"
			tabindex={index === selected ? 0 : -1}
			onclick={() => (selected = index)}
		>
			<span
				class="absolute -right-[22%] -bottom-[38%] -left-[12%] -z-1 h-[80%] rounded-[50%_60%_0_0/100%_100%_0_0] transition-transform duration-300 ease-bounce group-hover:-translate-y-1.5"
				style:background={hill}
			></span>
			<SpriteIcon
				name={icon}
				class="text-[2.5rem] transition-transform duration-300 ease-bounce group-hover:-translate-y-1.5"
			/>
			<span class="serif text-[1.2rem]">{label}</span>
		</button>
	{/each}
</div>
<div
	class="mt-12 mb-4 grid items-start gap-9 sm:mt-20 sm:grid-cols-2 sm:gap-x-12 lg:mb-8 lg:grid-cols-[minmax(0,1fr)_37rem] lg:gap-x-20"
	id="dish-panel"
	role="tabpanel"
	aria-labelledby={`dish-${dish.id}`}
>
	<div class="relative aspect-3/2 overflow-hidden leaf-lg bg-surface sm:order-last">
		{#each photos as { src, srcset }, index (src)}
			{#if hasTouchedTabs || index === selected}
				<img
					class={[
						'absolute inset-0 size-full object-cover transition-opacity duration-300',
						index !== selected && 'opacity-0'
					]}
					{src}
					{srcset}
					sizes="(min-width: 1001px) 518px, (min-width: 641px) 46vw, 92vw"
					alt={dishList[index].photoAlt}
					aria-hidden={index !== selected}
					loading="lazy"
					decoding="async"
				/>
			{/if}
		{/each}
	</div>
	<div class="min-h-[19rem] lg:min-h-0">
		<!-- this margin lifts the capitals level with the top of the photo -->
		<h3 class="-mt-[0.19em] serif text-[1.75rem] text-balance lg:text-[2.1rem]">{dish.title}</h3>
		<p class="mt-[1.4rem] text-pretty text-muted">{dish.summary}</p>
		{#key dish.id}
			<ul class="mt-[1.7rem] flex flex-wrap gap-2">
				{#each dish.ingredients as { name, group, icon }, index (name)}
					<li
						class="inline-flex min-h-[2.4rem] items-center gap-[0.45rem] leaf-sm px-[0.9rem] py-[0.3rem] text-[0.98rem] font-medium text-ink"
						style:background={foodColors[group]}
					>
						<span class="animate-hop" style:animation-delay={`${index * 50}ms`}>
							<SpriteIcon name={icon} />
						</span>
						{name}
					</li>
				{/each}
			</ul>
		{/key}
	</div>
</div>
