const mobileNav = window.matchMedia('(max-width: 760px)');
const moreNav = document.querySelector('.nav-more');
const moreToggle = moreNav.querySelector('summary');
const pageContent = document.querySelector('#content');
const browserTheme = document.querySelector('meta[name="theme-color"]');

function syncBrowserTheme() {
  const styles = getComputedStyle(document.documentElement);
  browserTheme.content = styles.getPropertyValue('--bg').trim();
}

new MutationObserver(syncBrowserTheme).observe(document.documentElement, {
  attributeFilter: ['data-theme'],
});
window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', syncBrowserTheme);
syncBrowserTheme();

document.querySelector('.skip-link').addEventListener('click', (event) => {
  event.preventDefault();
  pageContent.focus();
});

function resetNavigation() {
  moreNav.open = !mobileNav.matches;
}

resetNavigation();
mobileNav.addEventListener('change', resetNavigation);
window.addEventListener('hashchange', () => {
  if (mobileNav.matches) moreNav.open = false;
});

document.querySelector('.nav').addEventListener('click', (event) => {
  if (!mobileNav.matches || !event.target.closest('[data-tab]')) return;
  moreNav.open = false;
  pageContent.focus({ preventScroll: true });
});

document.addEventListener('click', (event) => {
  if (mobileNav.matches && moreNav.open && !moreNav.contains(event.target)) {
    moreNav.open = false;
  }
});

document.addEventListener('keydown', (event) => {
  if (event.key === 'Escape' && mobileNav.matches && moreNav.open) {
    moreNav.open = false;
    moreToggle.focus();
  }
});
