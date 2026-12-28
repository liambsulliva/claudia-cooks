<script lang="ts">
	import { clock, Countdown } from '../../lib/countdown.svelte';
	import PauseIcon from '../icons/PauseIcon.svelte';
	import PlayIcon from '../icons/PlayIcon.svelte';
	import UndoIcon from '../icons/UndoIcon.svelte';

	const fortyMinutes = 2400;
	const timer = new Countdown(fortyMinutes);

	const label = $derived(
		timer.isFinished ? 'Reset timer' : timer.isRunning ? 'Pause timer' : 'Start timer'
	);

	const handleClick = () => {
		if (timer.isFinished) timer.reset(fortyMinutes);
		else if (timer.isRunning) timer.pause();
		else timer.start();
	};
</script>

<div class="flex items-center justify-between gap-4 [&_svg]:w-4.5">
	<span class="big-number" role="timer">{timer.isFinished ? 'Done' : clock(timer.left)}</span>
	<button type="button" class="round-button" aria-label={label} onclick={handleClick}>
		{#if timer.isFinished}<UndoIcon />{:else if timer.isRunning}<PauseIcon />{:else}<PlayIcon
			/>{/if}
	</button>
	<span class="sr-only" role="status">{timer.isFinished ? 'Timer, Done' : ''}</span>
</div>
