<script lang="ts">
	interface Props {
		name: string;
		class?: string;
	}

	let { name, class: className = '' }: Props = $props();
</script>

<svg class={['size-[1em] flex-none', className]} aria-hidden="true">
	<use href={`#${name}`} />
</svg>
