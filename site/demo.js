// The hover demo. What shows is written on the elements as classes, and style.css does the rest:
//   shown      the unit's nameplate is over its head
//   at-cursor  the nameplate follows the mouse instead
const scene = document.getElementById('scene');
const addon = document.getElementById('addon');
const alwaysOn = document.getElementById('always-on');
const foreverUI = document.getElementById('foreverui');
const units = [...scene.querySelectorAll('button')];

for (const unit of units) {
  unit.style.setProperty('--left', unit.dataset.x + '%');
  unit.style.setProperty('--bottom', unit.dataset.y + '%');
  const health = unit.querySelector('health');
  health.style.setProperty('--health', health.dataset.health + '%');
}

function clear() {
  for (const unit of units) {
    unit.classList.remove('shown', 'at-cursor');
  }
}

function reveal(unit, mouse) {
  clear();
  unit.classList.add('shown');
  // As in the add-on, a nameplate that's already over the unit's head stays there.
  const overHead = alwaysOn.checked && unit.dataset.group;
  if (mouse && !overHead) {
    const box = unit.getBoundingClientRect();
    unit.style.setProperty('--mouse-x', mouse.clientX - box.left + 'px');
    unit.style.setProperty('--mouse-y', mouse.clientY - box.top + 'px');
    unit.classList.add('at-cursor');
  }
  if (unit.dataset.group) {
    for (const other of units) {
      if (other.dataset.group === unit.dataset.group) {
        other.classList.add('shown');
      }
    }
  }
}

function setMode() {
  scene.dataset.nameplates = addon.checked ? 'hover' : 'always';
  scene.dataset.groups = alwaysOn.checked ? 'always' : 'hover';
  scene.dataset.look = foreverUI.checked ? 'foreverui' : 'game';
  alwaysOn.disabled = !addon.checked;
  clear();
}

for (const unit of units) {
  unit.addEventListener('pointermove', (event) => {
    if (event.pointerType === 'mouse' && addon.checked) {
      reveal(unit, event);
    }
  });
  unit.addEventListener('pointerleave', (event) => {
    if (event.pointerType === 'mouse') {
      clear();
    }
  });
  unit.addEventListener('focus', () => {
    if (unit.matches(':focus-visible')) {
      reveal(unit);
    }
  });
  unit.addEventListener('blur', clear);
}

// Taps, and Enter or Space. A mouse click has already been handled by pointermove.
scene.addEventListener('click', (event) => {
  const unit = event.target.closest('button');
  if (!unit) {
    clear();
  } else if (event.pointerType !== 'mouse') {
    reveal(unit);
  }
});

addon.addEventListener('change', setMode);
alwaysOn.addEventListener('change', setMode);
foreverUI.addEventListener('change', setMode);
setMode(); // a reloaded page can come back with the boxes as they were left
