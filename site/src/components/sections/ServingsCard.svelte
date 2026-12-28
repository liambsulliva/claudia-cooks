<script lang="ts">
	import { formatAmount, formatCount, scaleAmount } from '../../lib/amounts';
	import { servingsLabel, stepServings } from '../../lib/servings';
	import MinusIcon from '../icons/MinusIcon.svelte';
	import PlusIcon from '../icons/PlusIcon.svelte';

	const baseServings = 6;
	let servings = $state(baseServings);

	const fewer = $derived(stepServings(servings, -1));
	const more = $derived(stepServings(servings, 1));
	const factor = $derived(servings / baseServings);
	const lines = $derived([
		{
			name: 'Yukon Gold potatoes',
			amount: formatAmount(scaleAmount({ value: 2, unit: 'lb' }, factor), 'us')
		},
		{ name: 'Garlic', amount: formatCount(3 * factor, 'clove', 'cloves') },
		{
			name: 'Swiss cheese',
			amount: formatAmount(scaleAmount({ value: 1, unit: 'cup' }, factor), 'us')
		}
	]);
</script>

<div class="flex items-center justify-between gap-4 [&_svg]:w-4.5">
	<span class="big-number" role="status" aria-label={servingsLabel(servings)}>{servings}</span>
	<span class="flex gap-2">
		<button
			type="button"
			class="round-button"
			aria-label="Fewer servings"
			disabled={!fewer}
			onclick={() => (servings = fewer ?? servings)}
		>
			<MinusIcon />
		</button>
		<button
			type="button"
			class="round-button"
			aria-label="More servings"
			disabled={!more}
			onclick={() => (servings = more ?? servings)}
		>
			<PlusIcon />
		</button>
	</span>
</div>
<dl class="mt-auto grid gap-1">
	{#each lines as { name, amount } (name)}
		<div class="flex justify-between gap-4">
			<dt>{name}</dt>
			<dd class="font-semibold tabular-nums">{amount}</dd>
		</div>
	{/each}
</dl>
