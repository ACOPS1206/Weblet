const result = await fetch('./data.json');
if (!result.ok) throw new Error('Fetch failed: ' + result.status);
const data = await result.json();
document.querySelector('#status').textContent = data.message;
console.info('ES module and local fetch succeeded', data);
let count = 0;
document.querySelector('#count').addEventListener('click', event => {
  event.target.textContent = 'Tapped ' + (++count) + ' times';
  console.log('Tap', count);
});
