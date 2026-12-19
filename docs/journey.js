const stops = Array.from(document.querySelectorAll('[data-i]'));
const story = document.querySelector('#story');
const messages = [
  story.textContent,
  'A passenger’s phone picks up an encrypted copy over Bluetooth. The car takes it down the road, out of range of your phone.',
  'Near town, the phone meets a neighbour’s computer running HopFerry. The computer keeps a copy even after the car drives away.',
  'Your friend comes within range, receives the message and sends a delivery confirmation. That confirmation has to find its way back too.'
];
let current = 0;
function show(i) {
  current = i;
  window.dispatchEvent(new CustomEvent("route-step",{detail:i}));
  stops.forEach((stop, j) => stop.setAttribute('aria-pressed', i === j));
  document.querySelector('#step').textContent = '0' + (i + 1) + ' / 04';
  story.textContent = messages[i];
  document.querySelector('#next').textContent = i === 3 ? '↺' : '→';
}
stops.forEach((stop,i) => stop.addEventListener('click', () => show(i)));
document.querySelector('#next').addEventListener('click', () => show((current + 1) % 4));
