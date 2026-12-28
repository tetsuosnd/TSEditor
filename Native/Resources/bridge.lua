local a=vim.api
vim.o.swapfile=false
vim.o.autoindent=true
vim.o.expandtab=true
vim.o.shiftwidth=4
vim.o.tabstop=4
vim.o.backspace='indent,eol,start'
vim.o.showmode=false
local sequence=0
local channel
local function pos(p)
  local row,col=p[1],p[2]
  local s=a.nvim_buf_get_lines(0,row-1,row,false)[1] or ''
  return {row-1,s:sub(1,col)}
end
local function report()
  local m=a.nvim_get_mode().mode
  local anchor=nil
  if m=='v' or m=='V' then anchor=pos({vim.fn.line('v'),vim.fn.col('v')-1}) end
  a.nvim_chan_send(channel,vim.json.encode({sequence=sequence,lines=a.nvim_buf_get_lines(0,0,-1,false),cursor=pos(a.nvim_win_get_cursor(0)),mode=m,anchor=anchor})..'\n')
end
local partial=''
channel=vim.fn.stdioopen({on_stdin=function(_,data)
  if #data==1 and data[1]=='' then vim.cmd('qa!'); return end
  data[1]=partial..data[1]
  partial=table.remove(data)
  for _,line in ipairs(data) do
    local d=vim.json.decode(line)
    sequence=d.sequence or sequence
    if d.initial and #d.initial>0 then
      vim.bo.undolevels=-1
      a.nvim_buf_set_lines(0,0,-1,false,d.initial)
      vim.bo.undolevels=-123456
    end
    if d.lines then
      vim.bo.undolevels=-1
      a.nvim_buf_set_lines(0,0,-1,false,d.lines)
      vim.bo.undolevels=-123456
    elseif d.draft then
      local inserting=a.nvim_get_mode().mode=='i'
      if not vim.deep_equal(d.draft,a.nvim_buf_get_lines(0,0,-1,false)) then
        a.nvim_buf_set_lines(0,0,-1,false,d.draft)
      end
      local prefix=d.at[2]
      if not inserting then prefix=vim.fn.strcharpart(prefix,0,math.max(0,vim.fn.strchars(prefix)-1)) end
      a.nvim_win_set_cursor(0,{d.at[1]+1,#prefix})
      if inserting then a.nvim_input('<Esc>') end
    elseif d.click then
      a.nvim_win_set_cursor(0,{d.click[1]+1,#d.click[2]})
    elseif d.search then
      vim.fn.setreg('/',d.search)
      pcall(vim.fn.search,d.search,'w')
    elseif d.paste then
      a.nvim_paste(d.paste,true,-1)
    elseif d.key then
      a.nvim_input(d.key)
    end
    vim.defer_fn(report,5)
  end
end})
