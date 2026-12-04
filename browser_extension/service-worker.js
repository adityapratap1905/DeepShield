const MENU_IDS = {
  text: 'deepshield-review-selection',
  image: 'deepshield-scan-image',
  link: 'deepshield-check-link',
};

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: MENU_IDS.text,
      title: 'Review selected text with DeepShield',
      contexts: ['selection'],
    });
    chrome.contextMenus.create({
      id: MENU_IDS.image,
      title: 'Prepare this image for a DeepShield scan',
      contexts: ['image'],
    });
    chrome.contextMenus.create({
      id: MENU_IDS.link,
      title: 'Check this link with DeepShield',
      contexts: ['link'],
    });
  });
});

chrome.contextMenus.onClicked.addListener(async (info) => {
  const pending = {};
  if (info.menuItemId === MENU_IDS.text && info.selectionText) {
    pending.text = info.selectionText.slice(0, 20000);
    pending.pageUrl = info.pageUrl || '';
  } else if (info.menuItemId === MENU_IDS.image && info.srcUrl) {
    pending.imageUrl = info.srcUrl;
    pending.pageUrl = info.pageUrl || '';
  } else if (info.menuItemId === MENU_IDS.link && info.linkUrl) {
    pending.url = info.linkUrl;
    pending.pageUrl = info.pageUrl || '';
  } else {
    return;
  }
  await chrome.storage.session.set({ deepshieldPending: pending });
  await chrome.tabs.create({ url: chrome.runtime.getURL('popup.html?fromContext=1') });
});
