// Penna × SillyTavern:把最新那条回复交给 Penna 写提示词、出图,图片作为一条消息贴回聊天。
// 走的是 Penna 的对外接口(docs/plugin-spec.md 第 5、9 节)的 story_illustrate:Penna 把剧情发进工作台的对话,
// Agent 在「SillyTavern」系列里新开一页写成稿,再用眼前的工作流出图。
import { saveBase64AsFile } from '../../../utils.js';
import { getMessageTimeStamp, humanizedDateTime } from '../../../RossAscends-mods.js';
import { MEDIA_DISPLAY, MEDIA_SOURCE, MEDIA_TYPE, VIDEO_EXTENSIONS } from '../../../constants.js';
import { SlashCommandParser } from '../../../slash-commands/SlashCommandParser.js';
import { SlashCommand } from '../../../slash-commands/SlashCommand.js';

const KEY = 'penna';
const DEFAULT_URL = 'http://127.0.0.1:47860/mcp';

const zh = (localStorage.getItem('language') || navigator.language || '').startsWith('zh');
const T = zh ? {
    menu: 'Penna 出图',
    noText: '这条消息没有文字',
    url: 'Penna 地址',
    token: '令牌',
    hint: '先在 Penna「设置 → 实验性功能 → 插件」打开「对外接口」,再点「连接 Penna」,到 Penna 窗口里点「允许」,令牌会自动填好并保存。',
    connect: '连接 Penna',
    waiting: '到 Penna 窗口里点「允许」…',
    connected: '已连接,令牌已保存',
    refused: 'Penna 没有允许:确认对外接口已打开,再连接一次',
    saved: '已保存',
    working: 'Penna 正在写提示词并出图…',
    busy: 'Penna 还在出上一张',
    noReply: '没有可以画的回复',
    offline: '连不上 Penna:确认 Penna 开着、对外接口已打开',
    moved: '聊天已经换了,这张图没有贴回去',
    help: '把最新那条回复(或写在命令后面的文字)交给 Penna 写提示词并出图,返回提示词。',
} : {
    menu: 'Penna image',
    noText: 'This message has no text',
    url: 'Penna address',
    token: 'Token',
    hint: 'In Penna, turn on External API (Settings → Experimental → Plugins), click Connect to Penna, then Allow in the Penna window. The token is filled in and saved for you.',
    connect: 'Connect to Penna',
    waiting: 'Click Allow in the Penna window…',
    connected: 'Connected; token saved',
    refused: 'Penna did not allow it: make sure External API is on, then connect again',
    saved: 'Saved',
    working: 'Penna is writing the prompt and generating…',
    busy: 'Penna is still working on the last one',
    noReply: 'No reply to illustrate',
    offline: 'Cannot reach Penna: make sure it is running with the External API on',
    moved: 'The chat changed; the image was not posted',
    help: 'Send the latest reply (or the given text) to Penna for a prompt and an image. Returns the prompt.',
};

function ctx() {
    return SillyTavern.getContext();
}

function settings() {
    const all = ctx().extensionSettings;
    all[KEY] ??= { url: DEFAULT_URL, token: '' };
    return all[KEY];
}

function status(text) {
    $('#penna_status').text(text);
}

/** 找 Penna 要令牌:Penna 弹框问用户,点了允许就拿到,填进设置并保存。 */
async function pair() {
    status(T.waiting);
    let res;
    try {
        res = await fetch(new URL('/pair', settings().url || DEFAULT_URL), {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ name: 'SillyTavern' }),
        });
    } catch {
        status(T.offline);
        throw new Error(T.offline);
    }
    if (!res.ok) {
        status(T.refused);
        throw new Error(T.refused);
    }
    const { token } = await res.json();
    settings().token = token;
    $('#penna_token').val(token);
    ctx().saveSettingsDebounced();
    status(T.connected);
    return token;
}

/** 调 Penna 接口的一个工具,返回 structuredContent;做不成时抛出给人看的错误。
 *  没有令牌、或令牌失效了(Penna 里重新生成过)就先配对一次。 */
async function penna(tool, args, retried = false) {
    const { url } = settings();
    const token = settings().token || await pair();
    let res;
    try {
        res = await fetch(url || DEFAULT_URL, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
            body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: tool, arguments: args } }),
        });
    } catch {
        throw new Error(T.offline);
    }
    if (res.status === 401 && !retried) {
        settings().token = '';
        return penna(tool, args, true);
    }
    if (!res.ok) throw new Error(`Penna HTTP ${res.status}`);
    const body = await res.json();
    if (body.error) throw new Error(body.error.message);
    if (body.result?.isError) throw new Error(body.result.content?.[0]?.text || 'Penna');
    return body.result.structuredContent;
}

let busy = false;

/** 读 [text](空着就用最新那条角色回复)→ Penna 写提示词、出图 → 图贴回聊天。返回提示词。 */
async function illustrate(text) {
    if (busy) {
        toastr.warning(T.busy, 'Penna');
        return '';
    }
    const c = ctx();
    const story = String(text ?? '').trim() || c.chat.findLast((m) => !m.is_user && !m.is_system)?.mes;
    if (!story) {
        toastr.warning(T.noReply, 'Penna');
        return '';
    }
    const card = c.characters[c.characterId];
    const background = card ? c.substituteParams(`${card.name}\n${card.description ?? ''}`).slice(0, 4000) : '';
    const chatId = c.getCurrentChatId();
    busy = true;
    const toast = toastr.info(T.working, 'Penna', { timeOut: 0, extendedTimeOut: 0, tapToDismiss: false });
    try {
        const { prompt, images, data } = await penna('story_illustrate', { text: story, context: background, inline: true });
        if (ctx().getCurrentChatId() !== chatId) {
            toastr.warning(T.moved, 'Penna');
            return prompt;
        }
        const name = c.groupId ? 'Penna' : c.name2;
        const media = [];
        for (const [i, path] of images.entries()) {
            const ext = path.split('.').pop().toLowerCase();
            const url = await saveBase64AsFile(data[i], name, `penna_${humanizedDateTime()}_${i}`, ext);
            const video = VIDEO_EXTENSIONS.includes(ext);
            media.push({ url, type: video ? MEDIA_TYPE.VIDEO : MEDIA_TYPE.IMAGE, title: prompt, source: MEDIA_SOURCE.GENERATED });
        }
        // 和自带的生图扩展从魔杖出图一样:一条隐藏的消息,不进发给模型的上下文。
        const message = {
            name,
            is_user: false,
            is_system: true,
            send_date: getMessageTimeStamp(),
            mes: '',
            extra: { media, media_display: MEDIA_DISPLAY.GALLERY, media_index: 0, inline_image: false },
        };
        c.chat.push(message);
        const id = c.chat.length - 1;
        await c.eventSource.emit(c.eventTypes.MESSAGE_RECEIVED, id, 'extension');
        c.addOneMessage(message);
        await c.eventSource.emit(c.eventTypes.CHARACTER_MESSAGE_RENDERED, id, 'extension');
        await c.saveChat();
        return prompt;
    } catch (e) {
        toastr.error(e.message, 'Penna');
        return '';
    } finally {
        busy = false;
        toastr.clear(toast);
    }
}

function addSettings() {
    const s = settings();
    const html = `
<div class="inline-drawer">
    <div class="inline-drawer-toggle inline-drawer-header">
        <b>Penna</b>
        <div class="inline-drawer-icon fa-solid fa-circle-chevron-down down"></div>
    </div>
    <div class="inline-drawer-content">
        <label for="penna_url">${T.url}</label>
        <input id="penna_url" class="text_pole" type="text">
        <label for="penna_token">${T.token}</label>
        <input id="penna_token" class="text_pole" type="password" autocomplete="off">
        <div class="flex-container alignItemsCenter">
            <div id="penna_connect" class="menu_button" style="width: auto; white-space: nowrap;">${T.connect}</div>
            <small id="penna_status"></small>
        </div>
        <small>${T.hint}</small>
    </div>
</div>`;
    $('#extensions_settings2').append(html);
    $('#penna_url').val(s.url).on('input', function () {
        settings().url = String($(this).val()).trim();
        ctx().saveSettingsDebounced();
        status(T.saved);
    });
    $('#penna_token').val(s.token).on('input', function () {
        settings().token = String($(this).val()).trim();
        ctx().saveSettingsDebounced();
        status(T.saved);
    });
    $('#penna_connect').on('click', () => pair().catch(() => {}));
}

function addMenuButton() {
    const button = $(`
<div id="penna_gen" class="list-group-item flex-container flexGap5">
    <div class="fa-solid fa-feather-pointed extensionsMenuExtensionButton"></div>
    <span>${T.menu}</span>
</div>`);
    button.on('click', () => illustrate(''));
    $('#extensionsMenu').append(button);
}

/** 每条消息「…」里的羽毛笔:画这一条。加进消息模板,已经画出来的消息也补上。 */
function addMessageButton() {
    const button = `<div title="${T.menu}" class="mes_button penna_message_gen fa-solid fa-feather-pointed"></div>`;
    $('#message_template .extraMesButtons').prepend(button);
    $('#chat .mes .extraMesButtons').not(':has(.penna_message_gen)').prepend(button);
    $(document).on('click', '.penna_message_gen', function () {
        const id = Number($(this).closest('.mes').attr('mesid'));
        const text = String(ctx().chat[id]?.mes ?? '').trim();
        if (text) illustrate(text);
        else toastr.warning(T.noText, 'Penna');
    });
}

jQuery(() => {
    addSettings();
    addMenuButton();
    addMessageButton();
    SlashCommandParser.addCommandObject(SlashCommand.fromProps({
        name: 'penna',
        returns: 'the prompt Penna wrote',
        callback: (_args, text) => illustrate(text),
        helpString: T.help,
    }));
});
