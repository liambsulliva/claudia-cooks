<script lang="ts">
	const calories = 525;
	const macros = [
		{ name: 'Protein', grams: 38, share: 0.29, color: '#e08d80' },
		{ name: 'Carbs', grams: 42, share: 0.32, color: '#e6bd5a' },
		{ name: 'Fat', grams: 23, share: 0.39, color: '#ec9c55' }
	];
	const circumference = 2 * Math.PI * 40;
	const arcs = macros.map(({ share, color }, index) => ({
		color,
		length: share * circumference - 2,
		offset: -macros.slice(0, index).reduce((sum, macro) => sum + macro.share, 0) * circumference
	}));
</script>

<div class="hidden w-[8.2rem] text-center text-[0.8rem] sm:block">
	<svg
		class="mx-auto block w-[5.8rem]"
		viewBox="0 0 110 110"
		role="img"
		aria-label={`${calories} calories per serving, estimated`}
	>
		{#each arcs as { color, length, offset } (color)}
			<circle
				cx="55"
				cy="55"
				r="40"
				fill="none"
				stroke={color}
				stroke-width="13"
				stroke-dasharray={`${length} ${circumference}`}
				stroke-dashoffset={offset}
				transform="rotate(-90 55 55)"
			/>
		{/each}
		<g class="fill-ink" text-anchor="middle">
			<text x="55" y="58" class="font-display text-[22px] font-bold">{calories}</text>
			<text x="55" y="71" class="text-[11px]">kcal</text>
		</g>
	</svg>
	<p class="mt-[0.1rem] mb-1 text-[0.75rem] text-[#54604d]">Estimated</p>
	<dl class="grid grid-cols-[auto_1fr_auto] gap-x-[0.45rem] text-left">
		{#each macros as { name, grams, color } (name)}
			<div class="col-span-3 grid grid-cols-subgrid items-center">
				<span class="size-[0.55rem] rounded-[2px_50%_50%_50%]" style:background={color}></span>
				<dt>{name}</dt>
				<dd class="font-semibold">{grams} g</dd>
			</div>
		{/each}
	</dl>
	<p class="mt-0.5 text-[0.75rem] text-[#54604d]">Per serving</p>
</div>
