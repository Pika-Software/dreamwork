// copy buttons of the code blocks in the generated API pages
document.addEventListener('click', (event) => {
	const button = event.target instanceof Element ? event.target.closest('.dw-api .copy-btn') : null;
	if (button === null || !navigator.clipboard) return;

	const code = button.closest('.code-block')?.querySelector('code')?.innerText ?? '';
	navigator.clipboard.writeText(code).then(() => {
		button.textContent = 'Copied';
		setTimeout(() => (button.textContent = 'Copy'), 1200);
	}, () => {});
});
