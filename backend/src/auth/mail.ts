// 비밀번호 재설정 코드 메일. Resend의 HTTP API를 fetch로 부른다(패키지 추가 없음).
// shortcut: 도메인 인증 전 기본 발신 주소(onboarding@resend.dev)는 Resend 가입 계정 메일로만 보낼 수 있다.
//           팀원 누구에게나 보내려면 Resend에서 도메인을 인증하고 MAIL_FROM을 그 주소로 바꾼다.
export async function sendResetCode(
  apiKey: string,
  from: string,
  to: string,
  code: string,
): Promise<boolean> {
  try {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { Authorization: `Bearer ${apiKey}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        from,
        to,
        subject: '[Antifreeze] 비밀번호 재설정 코드',
        text: `비밀번호 재설정 코드: ${code}\n\n앱의 비밀번호 재설정 화면에 입력해 주세요. 10분 동안 쓸 수 있어요.\n요청하지 않았다면 이 메일을 무시해 주세요.`,
      }),
      signal: AbortSignal.timeout(10_000),
    });
    return res.ok;
  } catch {
    return false;
  }
}
