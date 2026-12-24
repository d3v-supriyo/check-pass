
function togglePasswordFields(action) {
    const KEY = '__checkPassRevealed';
    const revealed = globalThis[KEY] instanceof WeakSet
        ? globalThis[KEY]
        : (globalThis[KEY] = new WeakSet());

    const inputs = [];
    const seen = new Set();

    function walk(root) {
        if (!root) return;
        for (const el of root.querySelectorAll('input')) {
            if (seen.has(el)) continue;
            const isTracked = revealed.has(el);
            if (isTracked && el.type !== 'text') {
                revealed.delete(el);
            }
            if (el.type === 'password' || (isTracked && el.type === 'text')) {
                seen.add(el);
                inputs.push(el);
            }
        }
        for (const el of root.querySelectorAll('*')) {
            if (el.shadowRoot) {
                walk(el.shadowRoot);
            }
        }
    }

    walk(document);

    if (action === 'show') {
        for (const el of inputs) {
            if (el.type === 'password') {
                el.type = 'text';
                revealed.add(el);
            }
        }
    } else if (action === 'hide') {
        for (const el of inputs) {
            if (revealed.has(el) && el.type === 'text') {
                el.type = 'password';
                revealed.delete(el);
            }
        }
    }

    let revealedCount = 0;
    for (const el of inputs) {
        if (revealed.has(el) && el.type === 'text') {
            revealedCount += 1;
        }
    }

    return {
        total: inputs.length,
        revealed: revealedCount,
    };
}

async function runOnTab(tabId, action) {
    try {
        const results = await chrome.scripting.executeScript({
            target: { tabId, allFrames: true },
            func: togglePasswordFields,
            args: [action],
        });
        return results;
    } catch {
        return chrome.scripting.executeScript({
            target: { tabId, allFrames: false },
            func: togglePasswordFields,
            args: [action],
        });
    }
}

function summarize(results) {
    let total = 0;
    let revealed = 0;
    for (const entry of results) {
        if (entry.result) {
            total += entry.result.total;
            revealed += entry.result.revealed;
        }
    }
    return { total, revealed };
}

function flashBadge(tabId, text, color) {
    chrome.action.setBadgeBackgroundColor({ tabId, color });
    chrome.action.setBadgeTextColor({ tabId, color: '#ffffff' });
    chrome.action.setBadgeText({ tabId, text });
    setTimeout(() => {
        chrome.action.getBadgeText({ tabId }, (current) => {
            if (chrome.runtime.lastError || current !== text) return;
            chrome.action.setBadgeText({ tabId, text: '' });
        });
    }, 1500);
}

chrome.action.onClicked.addListener(async (tab) => {
    if (!tab || tab.id === undefined) return;
    const tabId = tab.id;

    try {
        const scan = summarize(await runOnTab(tabId, 'scan'));
        if (scan.total === 0) {
            await chrome.action.setTitle({
                tabId,
                title: 'Check Pass (click to show passwords)',
            });
            flashBadge(tabId, '0', '#6e7781');
            return;
        }

        const nextAction = scan.revealed > 0 ? 'hide' : 'show';
        const updated = summarize(await runOnTab(tabId, nextAction));
        const isShown = updated.revealed > 0;

        await chrome.action.setBadgeBackgroundColor({
            tabId,
            color: isShown ? '#1a7f37' : '#6e7781',
        });
        await chrome.action.setBadgeTextColor({ tabId, color: '#ffffff' });
        await chrome.action.setBadgeText({
            tabId,
            text: isShown ? 'ON' : '',
        });
        await chrome.action.setTitle({
            tabId,
            title: isShown
                ? 'Check Pass (shown — click to hide)'
                : 'Check Pass (click to show passwords)',
        });
    } catch {
        flashBadge(tabId, '!', '#cf4535');
    }
});
