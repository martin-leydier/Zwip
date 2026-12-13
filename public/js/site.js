function getCookie(cname) {
  let name = cname + "=";
  // Values are returned as stored: the caller decodes them (decoding twice breaks on '%')
  let ca = document.cookie.split(';');
  for(let i = 0; i <ca.length; i++) {
    let c = ca[i];
    while (c.charAt(0) == ' ') {
      c = c.substring(1);
    }
    if (c.indexOf(name) == 0) {
      return c.substring(name.length, c.length);
    }
  }
  return "";
}

function setCookie(cname, cvalue, exdays) {
  let d = new Date();
  d.setTime(d.getTime() + (exdays*24*60*60*1000));
  let expires = "expires="+ d.toUTCString();
  document.cookie = cname + "=" + cvalue + ";" + expires + ";path=/";
}

function getCart() {
  let cart = getCookie("cart");
  let cartArray = [];
  if (cart !== "") {
    try {
      cartArray = JSON.parse(decodeURIComponent(cart));
    }
    catch(err) {
      console.warn('Could not parse cookie, will reset its value');
      console.warn(err);
      setCart([]);
    }
  }
  return cartArray;
}

function setCart(cartArray) {
  setCookie("cart", encodeURIComponent(JSON.stringify(cartArray)), 30);
  document.getElementById('cartCount').textContent = cartArray.length
}

function addCart(path) {
  path = decodeURIComponent(path);
  let cartArray = getCart();
  if (!cartArray.includes(path)) {
    cartArray.push(path);
    setCart(cartArray);
  }
  console.debug("cart: " + getCart());
  event.stopImmediatePropagation();
}

function removeFromCart(path, removeNode) {
  path = decodeURIComponent(path);
  let cartArray = getCart();
  cartArray = cartArray.filter(function(el) {
    return el !== path;
  });
  setCart(cartArray);
  if (removeNode) {
      removeNode.remove();
  }
  if (cartArray.length === 0) {
    let empty = document.getElementById('emptyCart');
    if (empty) {
      empty.removeAttribute("hidden");
    }
  }
}

function clearCart() {
  setCart([]);
}

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

async function multiDownload() {
  let cartArray = getCart();
  for (let i = cartArray.length - 1; i >= 0; i--) {
    let link = document.createElement("a");
    link.download = cartArray[i];
    link.href = "/.zip?files=" + encodeURIComponent(cartArray[i]);
    link.click();
    // removeFromCart expects an encoded path, like the views give it
    removeFromCart(encodeURIComponent(cartArray[i]));
    await sleep(500);
  }
}

function generateBreadCrumb() {
  function createSeparator() {
    let separator = document.createElement("i");
    separator.className = "fas fa-slash path-separator";
    return separator;
  }
  function createPart(path, txt) {
    let lnk = document.createElement("a");
    lnk.href = path;
    lnk.textContent = txt;
    lnk.onclick = function() {
      event.preventDefault();
      navigateContent(path);
    }
    return lnk
  }
  function createSpecial(path) {
    let special = document.createElement("a");
    special.className = "header-inline-icon";
    special.href = "/" + path;
    special.onclick = function() {
      event.preventDefault();
      navigateContent("/" + path);
    }
    let specialIcon = document.createElement("i");
    special.appendChild(specialIcon);
    let specialText = document.createElement("span");
    specialText.className = "pl";
    special.appendChild(specialText);
    if (path === ".list") {
      specialIcon.className = "fas fa-cart-arrow-down larger-icon";
      specialText.textContent = "Cart";
    }
    else {
      specialIcon.className = "fas fa-download larger-icon";
      specialText.textContent = "Download";
    }
    return special;
  }
  let breadcrumb_tree = document.createElement("div");
  breadcrumb_tree.id = "breadcrumb";
  breadcrumb_tree.className = "item";

  let home = document.createElement("a");
  home.className = "header-inline-icon";
  home.href = "/";
  home.onclick = function() {
    event.preventDefault();
    navigateContent("/");
  }
  let homeIcon = document.createElement("i");
  homeIcon.className = "fas fa-home larger-icon";
  home.appendChild(homeIcon);
  let homeText = document.createElement("span");
  homeText.className = "pl";
  homeText.textContent = "Home";
  home.appendChild(homeText);
  breadcrumb_tree.appendChild(home)

  let curPathArray = window.location.pathname.split('/');
  let arrayLength = curPathArray.length;
  let path = "/";
  // Skip first as it is empty
  for (let i = 1; i < arrayLength; i++) {
    if (curPathArray[i] === "")
      continue;
    let breadcrumb_part;
    if (curPathArray[i] === ".list" || curPathArray[i] === ".download") {
      breadcrumb_part = createSpecial(curPathArray[i]);
    }
    else {
      path += curPathArray[i] + "/";
      breadcrumb_part = createPart(path, decodeURIComponent(curPathArray[i]));
    }
    breadcrumb_tree.appendChild(createSeparator());
    breadcrumb_tree.appendChild(breadcrumb_part);
  }
  let breadcrumb = document.getElementById('breadcrumb');
  breadcrumb.parentNode.replaceChild(breadcrumb_tree, breadcrumb);
}

// *path* is percent-encoded. It is re-encoded segment by segment so that '#', '?' or '%'
// in a name stay part of the path, while '/' (possibly sent as %2F) stays a separator.
function navigateContent(path, pushState = true) {
  path = decodeURIComponent(path).split('/').map(encodeURIComponent).join('/');
  if (path[0] !== '/')
    path = window.location.pathname + path
  // A path starting with '//' would be protocol-relative: a request to another host
  path = path.replace(/\/{2,}/g, '/');

  let header = document.querySelector('body > .header');
  header.classList.toggle('loading');

  let xhr = new XMLHttpRequest();
  xhr.onreadystatechange = function() {

    if(xhr.readyState === 4) {
      if (xhr.status >= 200 && xhr.status < 300) {
        if (pushState)
          history.pushState(null, null, path);

        let content = document.getElementById('content')
        content.parentNode.replaceChild(xhr.response.getElementById('content'), content);
        closeSearch();
      }
      else {
        console.error("Failed to load new page");
        console.error(xhr);
      }
      header.classList.toggle('loading');
      scroll(0,0);
      generateBreadCrumb();
    }
  };
  xhr.open("GET", path);
  xhr.responseType = "document";
  xhr.setRequestHeader("X-Requested-With", "XMLHttpRequest");
  xhr.send();
}

window.addEventListener("popstate", function(e) {
  navigateContent(location.pathname, false);
});

function searchHeader() {
  return document.querySelector('body > .header');
}

function isSearchOpen() {
  return searchHeader().classList.contains('search-open');
}

function isWordStart(chars, j) {
  if (j === 0)
    return true;
  let prev = chars[j - 1];
  let cur = chars[j];
  if (/[\s_\-.\/()\[\]]/.test(prev))
    return true;
  // camelCase and letter/digit transitions
  if (prev !== prev.toUpperCase() && cur !== cur.toLowerCase())
    return true;
  return /\d/.test(cur) !== /\d/.test(prev);
}

// Fuzzy match: every query character must appear in name, in order.
// Returns null when there is no match, otherwise the indices (in code points)
// of the best alignment, favouring consecutive runs and word starts.
function fuzzyMatch(query, name) {
  const CONSECUTIVE = 4, WORD_START = 3, GAP = 1;
  let q = Array.from(query.replace(/\s+/g, "")).map(c => c.toLowerCase());
  let chars = Array.from(name);
  let lower = chars.map(c => c.toLowerCase());
  let m = q.length, n = chars.length;
  if (m === 0)
    return [];
  if (m > n)
    return null;

  // score[i][j]: best score with q[i] matched at position j; from[i][j]: where q[i-1] was matched
  let score = [], from = [];
  for (let i = 0; i < m; i++) {
    score.push(new Array(n).fill(-Infinity));
    from.push(new Array(n).fill(-1));
    let best = -Infinity, bestAt = -1; // best score[i-1][k] for k < j - 1
    for (let j = i; j < n; j++) {
      if (i > 0 && j >= 2 && score[i - 1][j - 2] > best) {
        best = score[i - 1][j - 2];
        bestAt = j - 2;
      }
      if (lower[j] !== q[i])
        continue;
      let bonus = 1 + (isWordStart(chars, j) ? WORD_START : 0);
      if (i === 0) {
        score[i][j] = bonus - (j > 0 ? GAP : 0);
        continue;
      }
      let viaGap = best - GAP;
      let viaRun = j > 0 ? score[i - 1][j - 1] + CONSECUTIVE : -Infinity;
      if (viaRun >= viaGap && viaRun > -Infinity) {
        score[i][j] = viaRun + bonus;
        from[i][j] = j - 1;
      }
      else if (viaGap > -Infinity) {
        score[i][j] = viaGap + bonus;
        from[i][j] = bestAt;
      }
    }
  }

  let end = -1;
  for (let j = 0; j < n; j++) {
    if (score[m - 1][j] > -Infinity && (end < 0 || score[m - 1][j] > score[m - 1][end]))
      end = j;
  }
  if (end < 0)
    return null;
  let positions = new Array(m);
  for (let i = m - 1; i >= 0; i--) {
    positions[i] = end;
    end = from[i][end];
  }
  return positions;
}

// Replace the node's text with the name, wrapping matched characters in <mark>
function highlightName(node, name, positions) {
  node.textContent = "";
  let chars = Array.from(name);
  let matched = new Set(positions);
  let i = 0;
  while (i < chars.length) {
    let isMatch = matched.has(i);
    let start = i;
    while (i < chars.length && matched.has(i) === isMatch)
      i++;
    let text = document.createTextNode(chars.slice(start, i).join(""));
    if (isMatch) {
      let mark = document.createElement("mark");
      mark.className = "search-match";
      mark.appendChild(text);
      node.appendChild(mark);
    }
    else {
      node.appendChild(text);
    }
  }
}

function searchContent() {
  let input = document.getElementById('search');
  let query = input.value.trim().toLowerCase();
  let entries = document.querySelectorAll('#content > .entry:not(.parent-entry)');
  entries.forEach(function(entry) {
    let node = entry.querySelector('.content');
    if (node === null) {
      entry.classList.toggle('filtered', query !== "");
      return;
    }
    if (node.dataset.name === undefined)
      node.dataset.name = node.textContent;
    let name = node.dataset.name;
    let positions = query === "" ? [] : fuzzyMatch(query, name);
    entry.classList.toggle('filtered', positions === null);
    if (positions !== null && positions.length > 0)
      highlightName(node, name, positions);
    else
      node.textContent = name;
  });
}

function openSearch() {
  let input = document.getElementById('search');
  searchHeader().classList.add('search-open');
  input.focus();
  input.select();
}

function closeSearch() {
  let input = document.getElementById('search');
  searchHeader().classList.remove('search-open');
  input.value = "";
  input.blur();
  searchContent();
}

function toggleSearch() {
  if (isSearchOpen()) {
    closeSearch();
  } else {
    openSearch();
  }
}

document.onkeydown = function(e) {
  if (e.key === "/" && !isSearchOpen()) {
    e.preventDefault();
    openSearch();
  }
  else if (e.key === "Escape" && e.target.id === "search") {
    closeSearch();
  }
}
