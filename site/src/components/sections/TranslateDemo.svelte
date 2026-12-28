<script lang="ts">
	import { translate } from '../../content/home';
	import { ingredientIcons, translations, type Translation } from '../../data/translations';
	import { textTokens } from '../../lib/textTokens';
	import { onDestroy } from 'svelte';
	import RecipeLine from '../ui/RecipeLine.svelte';

	const sheetLines = ({
		kind,
		title,
		ingredientsLabel,
		ingredients,
		stepsLabel,
		steps
	}: Translation) => [kind, title, ingredientsLabel, ...ingredients, stepsLabel, ...steps];

	const firstIngredient = 3;
	const stepsHeading = firstIngredient + ingredientIcons.length;

	let selected = $state(0);
	let shown = $state(0);
	let written = $state(sheetLines(translations[0]));
	let isWriting = $state(false);
	let message = $state('');
	let timer: ReturnType<typeof setTimeout> | undefined;
	let sheet: HTMLElement;
	let languageButtons: HTMLButtonElement[] = [];
	const ingredients = $derived(written.slice(firstIngredient, stepsHeading));
	const steps = $derived(written.slice(stepsHeading + 1));

	const handleTranslate = () => {
		clearTimeout(timer);
		shown = selected;
		message = `Translating to ${translations[shown].englishName}`;
		languageButtons[shown].focus({ preventScroll: true });
		sheet.scrollIntoView({ block: 'nearest' });

		const lines = sheetLines(translations[shown]);
		const finish = () => {
			written = lines;
			isWriting = false;
			message = `Translated to ${translations[shown].englishName}`;
		};
		if (matchMedia('(prefers-reduced-motion: reduce)').matches) return finish();

		const tokens = lines.flatMap((line, index) =>
			textTokens(line).map((text) => ({ index, text }))
		);
		// phones hide the steps, so typing them there would only delay the finish
		const lastLine = matchMedia('(min-width: 641px)').matches ? lines.length : stepsHeading;
		written = [];
		isWriting = true;
		const writeNext = () => {
			const token = tokens.shift();
			if (!token || token.index >= lastLine) return finish();
			written[token.index] = (written[token.index] ?? '') + token.text;
			timer = setTimeout(writeNext, 15 + Math.random() * 45);
		};
		timer = setTimeout(writeNext, 350);
	};

	onDestroy(() => clearTimeout(timer));
</script>

{#snippet line(index: number)}
	{written[index]}{#if isWriting && index === Math.max(written.length - 1, 0)}<span
			class="ml-0.5 inline-block h-[1em] w-[0.45em] translate-y-[0.15em] bg-current"
			aria-hidden="true"
		></span>{/if}
{/snippet}

<div
	class="wrap grid grid-cols-1 items-center gap-[clamp(2rem,5vw,5rem)] py-[clamp(2.8rem,4.6vw,4rem)] lg:grid-cols-[minmax(0,1fr)_32rem] lg:items-stretch lg:gap-14"
>
	<div class="flex flex-col lg:pt-[2.4rem]">
		<h2 class="section-title lg:text-[3.1rem]">{translate.title}</h2>
		<p class="mt-[0.7rem] max-w-[38rem] text-pretty text-muted lg:mt-[1.1rem] lg:text-[1.2rem]">
			{translate.text}
		</p>
		<div class="needs-js mt-[1.8rem] lg:mt-auto">
			<p class="mb-[0.7rem] font-medium" id="languages-label">{translate.languages}</p>
			<div class="flex flex-wrap gap-2" role="group" aria-labelledby="languages-label">
				{#each translations as { code, language }, index (code)}
					<button
						bind:this={languageButtons[index]}
						type="button"
						class={[
							'min-h-[2.4rem] squish leaf-sm px-[0.9rem] py-[0.3rem] text-[0.98rem] font-medium',
							index === selected ? 'bg-butter text-ink' : 'bg-card'
						]}
						lang={code}
						aria-pressed={index === selected}
						onclick={() => (selected = index)}
					>
						{language}
					</button>
				{/each}
			</div>
			<div class="mt-4 min-h-13">
				{#if selected !== shown}
					<button type="button" class="solid-button animate-pop" onclick={handleTranslate}>
						Translate to {translations[selected].englishName}
					</button>
				{/if}
			</div>
			<span class="sr-only" role="status">{message}</span>
		</div>
	</div>

	<article
		bind:this={sheet}
		class="relative mx-auto aspect-[17/22] w-full rounded-[14px] bg-white p-4 font-paper text-[0.93rem] leading-[1.55] text-ink shadow-[0_1px_2px_rgb(38_62_50/0.16)] [--step-tile:#f1b272] xs:p-[1.2rem] sm:max-w-[32rem] sm:px-8 sm:py-6 sm:text-[1.08rem] sm:leading-[1.5] lg:mr-0"
		lang={translations[shown].code}
		aria-busy={isWriting}
		data-paper="translated"
	>
		<p class="text-[0.9rem] font-semibold text-[#7b440f]">{@render line(0)}</p>
		{#if written.length > 1}
			<h3
				class="mt-[0.1rem] mb-[0.4rem] serif text-[1.3rem] font-bold text-balance text-[#7b440f] xs:text-[1.5rem] sm:text-[1.8rem]"
			>
				{@render line(1)}
			</h3>
		{/if}
		{#if written.length > 2}
			<h4 class="mt-[0.6rem] mb-1 serif text-[1.1rem] sm:mt-3 sm:text-[1.25rem]">
				{@render line(2)}
			</h4>
		{/if}
		<ul>
			{#each ingredients as _, index (index)}
				<RecipeLine icon={ingredientIcons[index]}>
					{@render line(firstIngredient + index)}
				</RecipeLine>
			{/each}
		</ul>
		{#if written.length > stepsHeading}
			<div class="hidden sm:block">
				<h4 class="mt-[0.6rem] mb-1 serif text-[1.1rem] sm:mt-3 sm:text-[1.25rem]">
					{@render line(stepsHeading)}
				</h4>
				<ol>
					{#each steps as _, index (index)}
						<RecipeLine step={index + 1}>
							{@render line(stepsHeading + 1 + index)}
						</RecipeLine>
					{/each}
				</ol>
			</div>
		{/if}
	</article>
</div>

<style>
	[lang='ja'] :is(h3, h4) {
		font-family: system-ui, sans-serif;
		letter-spacing: 0;
	}
</style>
