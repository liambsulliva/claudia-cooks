<script lang="ts">
	import { tick } from 'svelte';
	import {
		amountRows,
		formatAmount,
		formatCount,
		scaleAmount,
		type Amount,
		type UnitSystem
	} from '../../lib/amounts';
	import { clock, Countdown } from '../../lib/countdown.svelte';
	import CheckIcon from '../icons/CheckIcon.svelte';
	import CrossIcon from '../icons/CrossIcon.svelte';
	import UndoIcon from '../icons/UndoIcon.svelte';
	import RecipeLine from '../ui/RecipeLine.svelte';
	import NutritionRing from './NutritionRing.svelte';
	import Popover from './Popover.svelte';
	import ServingsMenu from './ServingsMenu.svelte';

	type Answer = 'waiting' | 'accepted' | 'rejected';
	type ChipDetail = { amount?: Amount; system?: UnitSystem; seconds?: number };
	type OpenChip = ChipDetail & { anchor: HTMLElement; title: string };

	const baseServings = 4;
	const units: { id: UnitSystem; label: string }[] = [
		{ id: 'metric', label: 'Metric' },
		{ id: 'us', label: 'US' }
	];
	const pound: Amount = { value: 1, unit: 'lb' };
	const teaspoon: Amount = { value: 1, unit: 'tsp' };
	const tablespoon: Amount = { value: 1, unit: 'tbsp' };
	const twoTablespoons: Amount = { value: 2, unit: 'tbsp' };

	let servings = $state(baseServings);
	let system = $state<UnitSystem>('us');
	let flakes = $state<Answer>('waiting');
	let garlicStep = $state<Answer>('waiting');
	let openChip = $state.raw<OpenChip | null>(null);
	let undoButton = $state<HTMLButtonElement>();
	let sheet: HTMLElement;
	let timerChip: HTMLElement | undefined;
	let timerName = $state('');
	const timer = new Countdown();

	const factor = $derived(servings / baseServings);
	const isAnswered = $derived(flakes !== 'waiting' || garlicStep !== 'waiting');

	const answer = async (isAccepted: boolean, line: 'flakes' | 'step') => {
		const result = isAccepted ? 'accepted' : 'rejected';
		if (line === 'flakes') flakes = result;
		else garlicStep = result;
		await tick();
		undoButton?.focus({ preventScroll: true });
	};

	const handleUndo = async () => {
		flakes = 'waiting';
		garlicStep = 'waiting';
		await tick();
		sheet
			.querySelector<HTMLElement>('[aria-label="Accept change"]')
			?.focus({ preventScroll: true });
	};

	const handleChip = (event: MouseEvent, chip: ChipDetail) => {
		const anchor = event.currentTarget as HTMLElement;
		const isSame = openChip?.anchor === anchor;
		openChip = isSame ? null : { anchor, title: anchor.textContent?.trim() ?? '', ...chip };
	};

	const handleStart = (seconds: number) => {
		timerChip = openChip?.anchor;
		timerName = openChip?.title ?? '';
		timerChip?.focus({ preventScroll: true });
		openChip = null;
		timer.start(seconds);
	};

	const handleDismiss = () => {
		timer.reset();
		timerChip?.focus({ preventScroll: true });
	};

	const closeChip = () => (openChip = null);

	$effect(() => {
		void [servings, system];
		closeChip();
	});
</script>

{#snippet chip(label: string, color: string, detail: ChipDetail)}<button
		type="button"
		class={[
			'inline squish rounded-[0.2em_0.75em_0.75em_0.75em] px-[0.5em] py-[0.2em] leading-[24px] whitespace-nowrap hover:brightness-95 sm:py-0',
			color
		]}
		aria-haspopup="dialog"
		onclick={(event) => handleChip(event, detail)}
	>
		{label}
	</button>{/snippet}

{#snippet measure(base: Amount, shownIn: UnitSystem)}{@const amount = scaleAmount(
		base,
		factor
	)}{@render chip(formatAmount(amount, shownIn), 'bg-amount', {
		amount,
		system: shownIn
	})}{/snippet}

<!-- the app's unit switch leaves the amounts inside steps alone -->
{#snippet stepMeasure(base: Amount)}{@render measure(base, 'us')}{/snippet}

{#snippet garlicText(isNew: boolean)}
	{isNew ? 'Add garlic, ginger, and red pepper flakes' : 'Add garlic and ginger'} to vegetables; cook
	{#if garlicStep === 'waiting'}30 sec{:else}{@render chip('30 sec', 'bg-time', {
			seconds: 30
		})}{/if}.
{/snippet}

<div class="relative w-[min(100%,37rem)] min-w-0 text-ink lg:justify-self-end">
	<div
		class="mb-2 flex min-h-10 items-center justify-between gap-2 text-[0.95rem] font-semibold text-text"
	>
		<ServingsMenu bind:servings />
		{#if isAnswered}
			<button
				bind:this={undoButton}
				type="button"
				class="mr-auto ghost w-10 justify-center px-0 [&_svg]:w-4"
				aria-label="Undo"
				onclick={handleUndo}
			>
				<UndoIcon />
			</button>
		{/if}
		{#if timer.isRunning || timer.isFinished}
			<div
				class="absolute top-[2.4rem] right-[0.7rem] z-5 flex items-center gap-[0.6rem] rounded-[7px_19px_19px_19px] bg-[#a9c9d2] py-[0.15rem] pr-[0.3rem] pl-[0.9rem] text-ink tabular-nums ink-focus sm:static"
			>
				<span class="flex items-center gap-[0.4rem] [&_svg]:w-3" role="timer">
					{#if timer.isFinished}<CheckIcon />Done{:else}{clock(timer.left)}{/if}
				</span>
				<button
					type="button"
					class="grid size-8 place-items-center [&_svg]:w-3"
					aria-label="Dismiss timer"
					onclick={handleDismiss}
				>
					<CrossIcon />
				</button>
			</div>
		{/if}
		<span class="sr-only" role="status">{timer.isFinished ? `Timer, ${timerName}, Done` : ''}</span>
		<div class="flex" role="group" aria-label="Units">
			{#each units as { id, label } (id)}
				<button
					type="button"
					class={['min-h-9 leaf-sm px-[0.8rem]', system === id && 'bg-sage text-ink']}
					aria-pressed={system === id}
					onclick={() => (system = id)}
				>
					{label}
				</button>
			{/each}
		</div>
	</div>

	<div class="stack relative">
		<article
			bind:this={sheet}
			class="relative aspect-[17/22] rounded-[14px] bg-white px-[1.1rem] py-[0.8rem] font-paper text-[0.84rem] leading-normal shadow-[0_1px_2px_rgb(38_62_50/0.16)] [--step-tile:#ee9a7b] ink-focus xs:px-5 xs:py-[1.3rem] xs:text-[0.95rem] sm:px-[2.1rem] sm:py-8 sm:text-[0.93rem]"
		>
			<p class="text-[0.9rem] font-semibold text-[#96371a]">Sautés</p>
			<h2
				class="mt-[0.1rem] mb-[0.4rem] serif text-[1.35rem] font-bold text-[#96371a] xs:text-[1.55rem] sm:text-[1.9rem]"
			>
				Ginger Soy Tofu Stir-fry
			</h2>
			<p>A vibrant vegetable and tofu stir-fry with a savory soy-ginger glaze.</p>
			<div class="grid items-start gap-x-6 sm:grid-cols-[minmax(0,1fr)_auto]">
				<div>
					<h3 class="mt-[0.6rem] mb-[0.3rem] serif text-[1.25rem] sm:mt-[0.8rem]">Ingredients</h3>
					<ul>
						<RecipeLine icon="food-cube">
							{@render measure(pound, system)} firm tofu, pressed and cubed
						</RecipeLine>
						<RecipeLine icon="food-bell-pepper">
							{formatCount(factor, 'red bell pepper', 'red bell peppers')}, sliced
						</RecipeLine>
						<RecipeLine icon="food-broccoli">
							{formatCount(factor, 'head', 'heads')} broccoli, cut into florets
						</RecipeLine>
						<RecipeLine icon="food-garlic">
							{@render measure(tablespoon, system)} garlic, minced
						</RecipeLine>
						<RecipeLine icon="food-ginger">
							{@render measure(tablespoon, system)} ginger, minced
						</RecipeLine>
						{#if flakes === 'waiting'}
							<RecipeLine
								icon="food-hot-spices"
								change="added"
								onAnswer={(isAccepted) => answer(isAccepted, 'flakes')}
							>
								{formatAmount(scaleAmount(teaspoon, factor), system)} red pepper flakes
							</RecipeLine>
						{:else if flakes === 'accepted'}
							<RecipeLine icon="food-hot-spices">
								{@render measure(teaspoon, system)} red pepper flakes
							</RecipeLine>
						{/if}
						<RecipeLine icon="food-ketchup">
							{@render measure(twoTablespoons, system)} soy sauce
						</RecipeLine>
						<RecipeLine icon="food-jug">
							{@render measure(twoTablespoons, system)} vegetable oil
						</RecipeLine>
					</ul>
				</div>
				<NutritionRing />
			</div>
			<div class="hidden sm:block">
				<h3 class="mt-[0.8rem] mb-[0.3rem] serif text-[1.25rem]">Steps</h3>
				<ol>
					<RecipeLine step={1}>
						Blot tofu dry and sear in {@render stepMeasure(tablespoon)} oil until golden and crusted;
						pull tofu from pan.
					</RecipeLine>
					<RecipeLine step={2}>
						Heat remaining {@render stepMeasure(tablespoon)} oil; sear bell peppers and broccoli for
						{@render chip('3-4 min', 'bg-time', { seconds: 180 })} with a splash of water until tender-crisp.
					</RecipeLine>
					{#if garlicStep === 'waiting'}
						<RecipeLine step={3} change="removed">{@render garlicText(false)}</RecipeLine>
						<RecipeLine
							step={3}
							change="added"
							onAnswer={(isAccepted) => answer(isAccepted, 'step')}
						>
							{@render garlicText(true)}
						</RecipeLine>
					{:else}
						<RecipeLine step={3}>{@render garlicText(garlicStep === 'accepted')}</RecipeLine>
					{/if}
					<RecipeLine step={4}>
						Return tofu to pan, add soy sauce, and toss until glossy.
					</RecipeLine>
				</ol>
			</div>
		</article>
	</div>

	{#if openChip}
		{#key openChip}
			<Popover anchor={openChip.anchor} title={openChip.title} onClose={closeChip}>
				{#if openChip.amount}
					<dl class="mt-2 grid grid-cols-[auto_1fr] gap-x-4 gap-y-[0.2rem]">
						{#each amountRows(openChip.amount, openChip.system ?? system) as { label, value } (label)}
							<dt>{label}</dt>
							<dd class="font-semibold">{value}</dd>
						{/each}
					</dl>
				{:else if openChip.seconds}
					{@const seconds = openChip.seconds}
					<button
						type="button"
						class="mt-[0.8rem] min-h-10 squish leaf-sm bg-ink px-[1.1rem] font-semibold text-cream"
						onclick={() => handleStart(seconds)}
					>
						Start a {clock(seconds)} timer
					</button>
				{/if}
			</Popover>
		{/key}
	{/if}
</div>

<style>
	.stack::before,
	.stack::after {
		content: '';
		position: absolute;
		z-index: -1;
		inset: 0;
		border-radius: 14px;
		background: #e9ebe8;
		transform: rotate(-1.4deg) translate(-10px, 3px);
	}

	.stack::after {
		background: #f3f4f2;
		transform: rotate(-0.7deg) translate(-5px, 2px);
	}
</style>
