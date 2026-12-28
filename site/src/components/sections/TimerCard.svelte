<script lang="ts">
	import { clock, Countdown } from '../../lib/countdown.svelte';
	import PauseIcon from '../icons/PauseIcon.svelte';
	import PlayIcon from '../icons/PlayIcon.svelte';

	const fortyMinutes = 2400;
	const timer = new Countdown(fortyMinutes);

	const handleToggle = () => {
		if (timer.isRunning) timer.pause();
		else timer.start(timer.left || fortyMinutes);
	};
</script>

<div class="flex items-center justify-between gap-4 [&_svg]:w-4.5">
	<span class="big-number" role="timer">{clock(timer.left)}</span>
	<button
		type="button"
		class="round-button"
		aria-label={timer.isRunning ? 'Pause timer' : 'Start timer'}
		onclick={handleToggle}
	>
		{#if timer.isRunning}<PauseIcon />{:else}<PlayIcon />{/if}
	</button>
</div>
