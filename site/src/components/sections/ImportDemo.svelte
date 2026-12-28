<script lang="ts">
	import { bringIn } from '../../content/home';
	import { ingredientIcons, saltLine, translations } from '../../data/importedRecipe';
	import { type Snippet } from 'svelte';
	import RecipeLine from '../ui/RecipeLine.svelte';

	type Answer = 'waiting' | 'accepted' | 'rejected';

	let { children }: { children: Snippet } = $props();
	let selected = $state(0);
	let salt = $state<Answer>('waiting');
	let sheet: HTMLElement;
	const recipe = $derived(translations[selected]);

	const handleLanguage = (index: number) => {
		selected = index;
		if (salt === 'waiting') salt = 'accepted';
	};

	const handleAnswer = (isAccepted: boolean) => {
		salt = isAccepted ? 'accepted' : 'rejected';
		sheet.focus({ preventScroll: true });
	};

	const lineText = (line: string, index: number) =>
		index === saltLine && salt === 'rejected' ? recipe.saltAsPrinted : line;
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
		class="grid items-start sm:grid-cols-[minmax(0,16rem)_minmax(0,23.5rem)] sm:gap-4 lg:justify-end"
	>
		<div
			class="aspect-[17/22] w-[78%] overflow-hidden shadow-[0_1px_2px_rgb(38_62_50/0.16)] sm:w-auto"
			data-paper="original"
		>
			{@render children()}
		</div>
		<article
			bind:this={sheet}
			class="relative -mt-20 ml-auto aspect-[17/22] w-full rounded-[14px] bg-white p-4 font-paper text-[0.84rem] leading-[1.55] text-ink shadow-[0_0_18px_rgb(38_62_50/0.28)] outline-none xs:w-[92%] xs:p-[1.2rem] xs:text-[0.93rem] sm:mt-[2.4rem] sm:ml-0 sm:w-auto sm:px-6 sm:py-4 sm:text-[0.8rem] sm:leading-[1.35] sm:shadow-[0_1px_2px_rgb(38_62_50/0.16)]"
			lang={recipe.code}
			tabindex="-1"
			data-paper="imported"
		>
			<p class="text-[0.9rem] font-semibold text-[#7b440f]">{recipe.kind}</p>
			<h3
				class="mt-[0.1rem] mb-[0.4rem] serif text-[1.3rem] font-bold text-balance text-[#7b440f] xs:text-[1.5rem]"
			>
				{recipe.title}
			</h3>
			<h4 class="mt-[0.6rem] mb-1 serif text-[1.1rem] sm:mt-2 sm:text-[1.1rem]">
				{recipe.ingredientsLabel}
			</h4>
			<ul>
				{#each recipe.ingredients as line, index (line)}
					{@const isWaiting = index === saltLine && salt === 'waiting'}
					<RecipeLine
						icon={ingredientIcons[index]}
						change={isWaiting ? 'added' : undefined}
						onAnswer={isWaiting ? handleAnswer : undefined}
					>
						{lineText(line, index)}
					</RecipeLine>
				{/each}
			</ul>
			<div class="hidden sm:block">
				<h4 class="mt-[0.6rem] mb-1 serif text-[1.1rem] sm:mt-2 sm:text-[1.1rem]">
					{recipe.stepsLabel}
				</h4>
				<ol>
					{#each recipe.steps as step, index (step)}<RecipeLine step={index + 1}>
							{step}
						</RecipeLine>{/each}
				</ol>
			</div>
		</article>
	</div>
</div>

<style>
	[lang='ja'] :is(h3, h4) {
		font-family: system-ui, sans-serif;
		letter-spacing: 0;
	}
</style>
