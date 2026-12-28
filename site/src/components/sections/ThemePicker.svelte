<script lang="ts">
	import { themes } from '../../data/themes';

	let selected = $state(0);
	const previews = $derived([themes[selected].light, themes[selected].dark]);
</script>

<div class="grid gap-x-[1.8rem] gap-y-4 sm:grid-cols-[auto_1fr]">
	<fieldset class="grid grid-cols-2 content-start gap-[0.15rem] sm:grid-cols-1">
		<legend class="sr-only">Theme</legend>
		{#each themes as { name }, index (name)}
			<label
				class="flex min-h-[2.1rem] squish cursor-pointer items-center rounded-[4px_12px_12px_12px] px-[0.8rem] py-[0.2rem] has-checked:bg-butter has-checked:font-medium has-checked:text-ink has-focus-visible:outline-2 has-focus-visible:outline-offset-3 has-focus-visible:outline-(--focus-ring)"
			>
				<input class="sr-only" type="radio" name="theme" value={index} bind:group={selected} />
				{name}
			</label>
		{/each}
	</fieldset>
	<div class="grid min-h-48 grid-cols-2 gap-[0.8rem]" aria-hidden="true">
		{#each previews as { page, sidebar }, index (index)}
			<div
				class="grid grid-cols-[28%_1fr] overflow-hidden rounded-[10px] shadow-[0_0_0_1px_var(--color-line)]"
				style:background={page}
			>
				<span style:background={sidebar}></span>
				<span class="mx-[12%] mt-[12%] grid content-start gap-1.5 rounded-t-[5px] bg-white p-[14%]">
					<span class="h-[7px] w-3/4 rounded-[3px] bg-[#96371a]"></span>
					{#each { length: 3 }, line (line)}
						<span class="h-1 rounded-[3px] bg-ink/25"></span>
					{/each}
				</span>
			</div>
		{/each}
	</div>
</div>
