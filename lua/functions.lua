local vim = vim
local h = require 'helper'

-- disable backup ---
vim.opt.backup = false
vim.opt.writebackup = false

-- clip ---------------------------------------------------------------------------------------------
if vim.fn.has 'linux' == 1 and vim.env.SSH_CLIENT then
  vim.opt.clipboard = 'unnamedplus'
  vim.g.clipboard = {
    name = 'ssh-pbpaste',
    copy = {
      ['+'] = 'pbcopy',
      ['*'] = 'pbcopy',
    },
    paste = {
      ['+'] = 'pbpaste',
      ['*'] = 'pbpaste',
    },
    cache_enabled = 1,
  }
end

--- CHDIR ------------------------------------------------------------------------------------------

local change_current_directory = function()
  vim.cmd ':lcd %:h'
  vim.cmd ':pwd'
end

local show_file_path = function()
  local var = vim.fn.expand '%:p'
  print('Filepath: ' .. var)
end

local show_current_dir = function()
  local var = vim.fn.getcwd()
  print('PWD: ' .. var)
end

h.usercmd('ChangeCurrentDir', change_current_directory)
h.usercmd('Filepath', show_file_path)
h.usercmd('Pwd', show_current_dir)

--- DOC ------------------------------------------------------------------------------------------

-- TODO: open_memoに統合
local open_draft_memo = function()
  local file = 'DRAFT.md'
  local dir = os.getenv 'MEMO_DIR'
  local target = dir .. '/' .. file

  local win_count = vim.fn.winnr '$'
  local buf_name = vim.api.nvim_buf_get_name(0)
  local is_modified = vim.bo.modified

  if win_count == 1 and (buf_name == '' or buf_name == '[No Name]') and not is_modified then
    vim.api.nvim_command('edit ' .. target)
  else
    vim.api.nvim_command('vs ' .. target)
  end
end
h.usercmd('DocOpenDraftMemo', open_draft_memo)

local open_dialy_memo = function() -- ex. 2024-07.md
  -- local today = vim.fn.strftime('%Y-%m-%d', vim.fn.localtime())
  local today = vim.fn.strftime('%Y-%m', vim.fn.localtime())
  local dir = os.getenv 'MEMO_DIR'
  local target = dir .. '/' .. today .. '.md'

  local win_count = vim.fn.winnr '$'
  local buf_name = vim.api.nvim_buf_get_name(0)
  local is_modified = vim.bo.modified

  if win_count == 1 and (buf_name == '' or buf_name == '[No Name]') and not is_modified then
    vim.api.nvim_command('edit ' .. target)
  else
    vim.api.nvim_command('vs ' .. target)
  end
end

h.usercmd('DocOpenDailyMemo', open_dialy_memo)

----------------------------------------------------------------------------------------------------------
-- Paste Image on Markdown
local paste_image = function(opts)
  local basename = vim.fn.expand '%:r'
  local dirname = vim.fn.getcwd()
  local source = opts.args ~= '' and opts.args or 'local'
  local script = vim.fn.stdpath 'config' .. '/sh/paste_image.sh'
  local output = vim.fn.system({ script, basename, dirname, source })
  if vim.v.shell_error ~= 0 then
    vim.notify('画像の貼り付けに失敗しました: ' .. output, vim.log.levels.ERROR)
    return
  end
  local markdown
  for line in output:gmatch '[^\r\n]+' do
    if line:match '^!%[%]%(' then
      markdown = line
    end
  end
  if not markdown then
    vim.notify('画像の保存先が返されませんでした', vim.log.levels.ERROR)
    return
  end
  vim.api.nvim_put({ markdown }, 'l', true, true)
end
vim.api.nvim_create_user_command('PasteImage', paste_image, { nargs = '?' })
h.nmap('<Leader>S', '<CMD>PasteImage<CR>')

local function default_image_source()
  if vim.fn.has 'mac' == 1 then
    if vim.env.SSH_CONNECTION or vim.env.SSH_CLIENT then
      return 'mac'
    end
    if vim.env.TMUX_PANE then
      -- A pane may have started before an SSH client attached to its session.
      local output = vim.fn.systemlist { 'tmux', 'show-environment', '-t', vim.env.TMUX_PANE, 'SSH_CONNECTION' }
      if vim.v.shell_error == 0 and output[1] and output[1]:match '^SSH_CONNECTION=.+$' then
        return 'mac'
      end
    end
  end
  return 'local'
end

local function paste_default_image_keys()
  return '<Esc><Cmd>PasteImage ' .. default_image_source() .. '<CR>'
end

vim.keymap.set('i', '<C-v>', paste_default_image_keys, { expr = true, desc = 'Paste image' })
if vim.env.TMUX then
  vim.keymap.set('i', '<M-j>', paste_default_image_keys, { expr = true, desc = 'Paste image' })
  h.imap('<M-J>', '<ESC><CMD>PasteImage windows<CR>')
  for _, mode in ipairs { 'n', 'x', 'c', 's', 't' } do
    vim.keymap.set(mode, '<M-j>', '<C-v>')
    vim.keymap.set(mode, '<M-J>', '<C-v>')
  end
end

----------------------------------------------------------------------------------------------------------
-- Toogle Term on TMUX
local toggle_term_on_tmux = function()
  local tmux_pane_pid = vim.fn.system 'tmux display-message -p "#{pane_pid}"'
  vim.fn.system('~/bin/tmux-popup.sh ' .. tmux_pane_pid)
end
h.usercmd('ToggleTermOnTmux', toggle_term_on_tmux)

h.nmap('<c-g>', '<CMD>ToggleTermOnTmux<CR>')

----------------------------------------------------------------------------------------------------------
-- bash abbr
vim.api.nvim_create_augroup('sh', { clear = true })
vim.api.nvim_create_autocmd('FileType', {
  group = 'sh',
  pattern = 'sh',
  callback = function()
    vim.cmd [[
		abbr <buffer> env! #!/usr/bin/env
		]]
  end,
})

----------------------------------------------------------------------------------------------------------
-- Markdown abbr
vim.api.nvim_create_augroup('markdown', { clear = true })
vim.api.nvim_create_autocmd('FileType', {
  group = 'markdown',
  pattern = 'markdown',
  callback = function()
    vim.cmd [[
		" inoremap <expr><buffer> <C-d> strftime('%-m/%-d %a')
		" inoremap <expr><buffer> <C-t> strftime('%H:%M')
		abbr <buffer> tt - [ ]
		]]
  end,
})

----------------------------------------------------------------------------------------------------------
-- ToggleBullet:
function toggle_bullet()
  local row, _ = unpack(vim.api.nvim_win_get_cursor(0))
  local line = vim.api.nvim_get_current_line()
  local indent, content = line:match '^(%s*)(.*)$'
  local move_cursor = false

  -- 先頭の "- " または "* " を取り除いた本文
  local stripped = content:gsub('^%- ', ''):gsub('^%* ', '')
  local new_line

  -- 1. 既存のチェックボックス行なら即リターン（何もしない）
  --    stripped が "[ ]" や "[x]"、"[*]" の形式ならここで関数終了
  if stripped:match '^%[[ xX]?%]' then
    return
  -- 2. 箇条書きマーカーだけの行（- foo / * foo）はマーカーを外す
  elseif content:match '^%s*[%-%*]%s' then
    new_line = indent .. stripped
  -- 3. それ以外はチェックボックスを追加
  else
    new_line = indent .. '- ' .. stripped
    move_cursor = true
  end -- if の終わり

  -- 行を更新
  vim.api.nvim_set_current_line(new_line)
  -- 追加した場合のみ、カーソルを行末に移動
  if move_cursor then
    local col = #new_line
    vim.api.nvim_win_set_cursor(0, { row, col })
  end
end

-- vim.keymap.set('n', '<c-g>', toggle_bullet, { noremap = true, silent = true })
-- vim.keymap.set('i', '<c-g>', toggle_bullet, { noremap = true, silent = true })

-- ToggleCheckbox: 行頭チェックボックスを切り替え
function toggle_checkbox()
  -- カーソルの行番号と内容を取得
  local row, _ = unpack(vim.api.nvim_win_get_cursor(0))
  local line = vim.api.nvim_get_current_line()
  -- インデントと本文（先頭マーカー＋本文）を分離
  local indent, content = line:match '^(%s*)(.*)$'
  local move_cursor = false
  local new_line

  -- 先頭が "-" または "*" + " [ ]" あるいは " [x]" のパターンをキャプチャ
  local marker, checked, body = content:match '^([%-%*]) %[([ %txX])%] (.*)$'
  if marker then
    -- 既存チェックボックス行の場合はオン／オフをトグル
    if checked:match '%s' then
      -- unchecked -> check
      new_line = indent .. marker .. ' [x] ' .. body
    else
      -- checked -> uncheck
      new_line = indent .. marker .. ' [ ] ' .. body
    end
  else
    -- チェックボックスがない行の場合は、先頭マーカー（-/*）を保持して追加
    local m2, rest = content:match '^([%-%*])%s*(.*)$'
    if m2 then
      -- 先頭がマーカー付きの通常リスト行
      new_line = indent .. m2 .. ' [ ] ' .. rest
    else
      -- マーカーもない普通の行（必要に応じてここを変えてください）
      new_line = indent .. '- [ ] ' .. content
    end
    move_cursor = true
  end

  -- 行を更新
  vim.api.nvim_set_current_line(new_line)

  -- 追加したときだけカーソルを行末に移動
  if move_cursor then
    local col = #new_line
    vim.api.nvim_win_set_cursor(0, { row, col })
  end
end

vim.keymap.set('n', '<c-l>', toggle_checkbox, { noremap = true, silent = true })
vim.keymap.set('i', '<c-l>', toggle_checkbox, { noremap = true, silent = true })

-- Pomodoro Stamp
function pomo_stamp()
  local cur = vim.api.nvim_get_current_line()
  local now = os.date '*t'
  local end_h, end_m = now.hour, now.min
  local end_stamp = string.format('%02d:%02d', end_h, end_m)

  local sh, sm = cur:match '(%d?%d):(%d%d)%s*$'
  local is_task = cur:match '^%s*%-%s%[.%]'

  local pomo_dir = vim.fn.expand '$HOME/.tmux/plugins/tmux-pomo/scripts/cloud'

  if sh and sm then
    local start_h = tonumber(sh)
    local start_m = tonumber(sm)
    local diff = (end_h * 60 + end_m) - (start_h * 60 + start_m)
    if diff < 0 then
      diff = diff + 24 * 60
    end
    local start_stamp = string.format('%02d:%02d', start_h, start_m)
    local body = cur:gsub('%s*%d?%d:%d%d%s*$', '')
    vim.api.nvim_set_current_line(body .. ' ' .. start_stamp .. ' - ' .. end_stamp .. ' (' .. diff .. 'min)')
    if is_task then
      vim.fn.jobstart { pomo_dir .. '/main.sh', 'stop_ok' }
    end
  elseif cur == '' then
    vim.api.nvim_set_current_line(end_stamp)
  else
    vim.api.nvim_set_current_line(cur .. ' ' .. end_stamp)
    if is_task then
      local title = cur:gsub('^%s*', ''):gsub('^%-%s%[.%]%s*', ''):gsub('%s*%d?%d:%d%d.*$', '')
      vim.fn.jobstart { pomo_dir .. '/session-init.sh', title }
    end
  end
end

vim.api.nvim_create_autocmd('FileType', {
  pattern = 'markdown',
  callback = function()
    vim.api.nvim_buf_create_user_command(0, 'PomoStamp', pomo_stamp, {})
    vim.keymap.set('n', '<leader>s', pomo_stamp, { buffer = 0, desc = 'タイムスタンプを挿入/更新' })
  end,
})

-- ToggleList
vim.cmd [[

  " バッファローカル変数でトグル状態を管理
  function! s:InitToggleList()
      if !exists('b:toggle_list_enabled')
          let b:toggle_list_enabled = 0
      endif
  endfunction

  " ToggleList機能を切り替える関数
  function! ToggleList()
      " バッファローカル変数の初期化
      call s:InitToggleList()

      if b:toggle_list_enabled
          " トグルOFF: キーマッピングを無効化（バッファローカル）
          silent! iunmap <buffer> <Tab>
          silent! iunmap <buffer> <S-Tab>
          silent! iunmap <buffer> <C-M>
          silent! nunmap <buffer> <Tab>
          silent! nunmap <buffer> <S-Tab>
          silent! nunmap <buffer> <C-M>
          vnoremap <buffer> <Tab> >gv
          vnoremap <buffer> <S-Tab> <gv

          " format optionを戻す
          setlocal comments<
          setlocal formatoptions<

          let b:toggle_list_enabled = 0
          echo "ToggleList: OFF (buffer " . bufnr('%') . ")"
      else
          " トグルON: キーマッピングを設定（バッファローカル）
          " インサートモード
          inoremap <buffer> <Tab> <C-T>
          inoremap <buffer> <S-Tab> <C-D>
          " ノーマルモード
          nnoremap <buffer> <Tab> I<C-T><Esc>
          nnoremap <buffer> <S-Tab> I<C-D><Esc>
          " ビジュアルモード
          vnoremap <buffer> <Tab> >gv
          vnoremap <buffer> <S-Tab> <gv

          " format option
          setlocal comments=nb:>,
                \  comments+=b:-\ [\ ],b:-\ [x],b:-
                \  comments+=b:*,b:-,b:+,b:1.
          setlocal formatoptions-=c formatoptions+=jro

          let b:toggle_list_enabled = 1
          echo "ToggleList: ON (buffer " . bufnr('%') . ")"
      endif
  endfunction

  " バッファ固有の状態を確認する関数
  function! ToggleListStatus()
      call s:InitToggleList()
      if b:toggle_list_enabled
          echo "ToggleList: ON (buffer " . bufnr('%') . ")"
      else
          echo "ToggleList: OFF (buffer " . bufnr('%') . ")"
      endif
  endfunction

  " コマンドを定義
  command! ToggleList call ToggleList()
  command! ToggleListStatus call ToggleListStatus()

  " 初期設定: CTRL+T でToggleList実行
  " バッファ作成時に設定
  autocmd BufEnter * call s:InitToggleList() | inoremap <buffer> <C-t> <C-O>:call ToggleList()<CR>
  " ノーマルモードでも Option+T でToggleList実行
  autocmd BufEnter * nnoremap <buffer> <C-t> :call ToggleList()<CR>

]]

return {}
