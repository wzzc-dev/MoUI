///|
/// 关闭顺序回归:读循环阻塞在 master 上时,必须先让 shell 退出、读循环读到
/// EOF,再 close master fd。
///
/// 若在阻塞读未结束时直接 close(旧实现),macOS 内核会让 close 与 read 互等,
/// 进程变成 uninterruptible;这里会表现为测试挂住而不是断言失败。
async test "close_pty_after_reader waits for read loop EOF" {
  let pty = match @pty.Pty::spawn("/bin/sh", 24, 6) {
    Some(value) => value
    None => return
  }
  let reader_done : Ref[Bool] = Ref(false)
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true) <| () => {
      let discard = fn(_bytes : Bytes) -> Unit { () }
      @pty.pty_read_loop(pty, discard) catch {
        _ => ()
      }
      reader_done.val = true
    }
    // 先让读循环真正进入阻塞读,再走真实的关闭路径
    @async.sleep(50)
    close_pty_after_reader(pty, reader_done, timeout_ms=5000)
  })
  inspect(reader_done.val, content="true")
}
