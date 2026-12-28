// The screenshots, opened over the page. Without this script each one is a plain link to its picture.
const viewer = document.getElementById("viewer");
const shot = viewer.querySelector("shot");
const caption = viewer.querySelector("p");
const links = [...document.querySelectorAll("gallery a")];
let current = 0;

function show(index) {
  current = (index + links.length) % links.length; // past the last is the first again
  const link = links[current];
  const picture = link.firstElementChild.cloneNode(true); // a copy, so a phone gets its own version here too
  for (const image of [picture, ...picture.querySelectorAll("img")]) image.removeAttribute("loading");
  shot.replaceChildren(picture);
  caption.textContent = `${link.parentElement.querySelector("figcaption").textContent} (${current + 1} of ${links.length})`;
}

links.forEach((link, index) => link.addEventListener("click", (event) => {
  if (event.metaKey || event.ctrlKey || event.shiftKey) { return; } // a new tab or window, as usual
  event.preventDefault();
  show(index);
  viewer.showModal();
}));

viewer.addEventListener("click", (event) => {
  const button = event.target.closest("button");
  if (button?.dataset.step) {
    show(current + Number(button.dataset.step));
  } else if (button || !event.target.closest("img, p")) { // the close button, or beside the picture
    viewer.close();
  }
});

viewer.addEventListener("keydown", (event) => {
  if (event.key === "ArrowLeft") { show(current - 1); }
  if (event.key === "ArrowRight") { show(current + 1); }
});
