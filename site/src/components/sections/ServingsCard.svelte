<script lang="ts">
	import { formatAmount, formatCount, scaleAmount } from '../../lib/amounts';
	import MinusIcon from '../icons/MinusIcon.svelte';
	import PlusIcon from '../icons/PlusIcon.svelte';

	const baseServings = 6;
	const maxServings = 12;
	let servings = $state(baseServings);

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
	<span class="big-number" role="status" aria-label={`${servings} servings`}>{servings}</span>
	<span class="flex gap-2">
		<button
			type="button"
			class="round-button"
			aria-label="Fewer servings"
			disabled={servings === 1}
			onclick={() => servings--}
		>
			<MinusIcon />
		</button>
		<button
			type="button"
			class="round-button"
			aria-label="More servings"
			disabled={servings === maxServings}
			onclick={() => servings++}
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
