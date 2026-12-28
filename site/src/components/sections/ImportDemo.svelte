<script lang="ts">
	import { bringIn } from '../../content/home';
	import {
		ingredientIcons,
		originalRecipe,
		translations,
		unsureLine
	} from '../../data/importedRecipe';
	import RecipeLine from '../ui/RecipeLine.svelte';

	type Answer = 'waiting' | 'accepted' | 'rejected';

	let selected = $state(0);
	let nutmeg = $state<Answer>('waiting');
	let sheet: HTMLElement;
	const recipe = $derived(translations[selected]);
	const isEnglish = $derived(recipe.code === 'en');

	const handleLanguage = (index: number) => {
		selected = index;
		if (nutmeg === 'waiting') nutmeg = 'accepted';
	};

	const handleAnswer = (isAccepted: boolean) => {
		nutmeg = isAccepted ? 'accepted' : 'rejected';
		sheet.focus({ preventScroll: true });
	};

	const lineText = (line: string, index: number) =>
		index === unsureLine && nutmeg === 'rejected' && isEnglish
			? originalRecipe.ingredients[unsureLine]
			: line;
</script>

<div
	class="wrap grid grid-cols-1 items-center gap-[clamp(2rem,5vw,5rem)] py-[clamp(2.8rem,4.6vw,4rem)] lg:grid-cols-[minmax(0,1fr)_40.5rem] lg:items-stretch lg:gap-14"
>
	<div class="flex flex-col lg:pt-[2.4rem]">
		<h2 class="section-title lg:text-[3.1rem]">{bringIn.title}</h2>
		<p class="mt-[0.7rem] max-w-[38rem] text-pretty text-muted lg:mt-[1.1rem] lg:text-[1.2rem]">
			{bringIn.text}
		</p>
		<div class="mt-[1.8rem] lg:mt-auto">
			<p class="mb-[0.7rem] font-medium" id="languages-label">{bringIn.languages}</p>
			<div class="flex flex-wrap gap-2" role="group" aria-labelledby="languages-label">
				{#each translations as { code, language }, index (code)}
					<button
						type="button"
						class={[
							'min-h-[2.4rem] squish leaf-sm px-[0.9rem] py-[0.3rem] text-[0.98rem] font-medium',
							index === selected ? 'bg-butter text-ink' : 'bg-card'
						]}
						lang={code}
						aria-pressed={index === selected}
						onclick={() => handleLanguage(index)}
					>
						{language}
					</button>
				{/each}
			</div>
		</div>
	</div>

	<div
		class="grid items-start sm:grid-cols-[minmax(0,17rem)_minmax(0,22.5rem)] sm:gap-4 lg:justify-end"
	>
		<div
			class="relative aspect-[17/22] w-[78%] bg-white p-4 font-paper text-[0.74rem] leading-[1.45] text-[#1d1d1f] shadow-[0_1px_2px_rgb(38_62_50/0.16)] xs:p-5 xs:text-[0.8rem] sm:w-auto"
			data-paper="original"
		>
			<h3 class="mb-[0.4rem] text-[1.15rem] font-semibold">{originalRecipe.title}</h3>
			<ul class="list-disc pl-[1.1em]">
				{#each originalRecipe.ingredients as line (line)}
					<li>{line}</li>
				{/each}
			</ul>
			<ol class="mt-[0.7rem] list-decimal border-t border-[#c7c7cc] pt-[0.7rem] pl-[1.4em]">
				{#each originalRecipe.steps as step (step)}<li>{step}</li>{/each}
			</ol>
		</div>
		<article
			bind:this={sheet}
			class="relative -mt-28 ml-auto aspect-[17/22] w-full rounded-[14px] bg-white p-4 font-paper text-[0.84rem] leading-[1.55] text-ink shadow-[0_0_18px_rgb(38_62_50/0.28)] outline-none xs:w-[92%] xs:p-[1.2rem] xs:text-[0.93rem] sm:mt-[2.4rem] sm:ml-0 sm:w-auto sm:p-6 sm:shadow-[0_1px_2px_rgb(38_62_50/0.16)]"
			lang={recipe.code}
			tabindex="-1"
			data-paper="imported"
		>
			<p class="text-[0.9rem] font-semibold text-[#5a3d72]">{recipe.kind}</p>
			<h3
				class="mt-[0.1rem] mb-[0.4rem] serif text-[1.3rem] font-bold text-balance text-[#5a3d72] xs:text-[1.5rem]"
			>
				{recipe.title}
			</h3>
			<h4 class="mt-[0.6rem] mb-1 serif text-[1.1rem] xs:mt-4 xs:mb-[0.4rem] xs:text-[1.3rem]">
				{recipe.ingredientsLabel}
			</h4>
			<ul>
				{#each recipe.ingredients as line, index (line)}
					{@const isWaiting = index === unsureLine && nutmeg === 'waiting'}
					<RecipeLine
						icon={ingredientIcons[index]}
						change={isWaiting ? 'added' : undefined}
						onAnswer={isWaiting ? handleAnswer : undefined}
					>
						{lineText(line, index)}
					</RecipeLine>
				{/each}
			</ul>
			<h4 class="mt-[0.6rem] mb-1 serif text-[1.1rem] xs:mt-4 xs:mb-[0.4rem] xs:text-[1.3rem]">
				{recipe.stepsLabel}
			</h4>
			<ol><RecipeLine step={1}>{recipe.step}</RecipeLine></ol>
		</article>
	</div>
</div>

<style>
	[lang='ja'] :is(h3, h4) {
		font-family: system-ui, sans-serif;
		letter-spacing: 0;
	}
</style>
