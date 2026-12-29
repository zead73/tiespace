unit CsLogin;

(* In-TUI login screen.

   Accessibility: if ~/.cs-pw exists, its contents are used as the password
   automatically, so the user never has to type or paste it -- they only supply
   an email (remembered across logins in ~/.config/tiespace/last-email and
   pre-filled next time) and press Enter. The password field is still there for
   anyone who wants to type; a typed value overrides the file. *)

{$mode objfpc}{$H+}

interface

uses
  CsSession;

{ Returns True once logged in, False if the user quit (Esc). initialErr, if
  set, is shown as the starting status (e.g. why a session restore failed). }
function RunLogin(sess: TCsSession; const initialErr: string = ''): Boolean;

implementation

uses
  SysUtils, ncurses, CsHttp, CsUI, CsConfig, CsApi, CsRateLimit;

const
  PW_FILE = '.cs-pw';
  LAST_EMAIL_FILE = 'last-email';

function LoadPwFile(out pw: string): Boolean;
var
  raw: string;
begin
  pw := '';
  Result := ReadRawFile(HomeDir + PW_FILE, raw);
  if not Result then
    Exit;
  while (Length(raw) > 0) and (raw[Length(raw)] in [#10, #13]) do
    SetLength(raw, Length(raw) - 1);
  pw := raw;
  Result := pw <> '';
end;

function LoadLastEmail: string;
var
  s: string;
begin
  if ReadFileIfExists(ConfigPath(LAST_EMAIL_FILE), s) then
    Result := Trim(s)
  else
    Result := '';
end;

procedure SaveLastEmail(const email: string);
begin
  WriteSecretFile(ConfigPath(LAST_EMAIL_FILE), email);
end;

function RunLogin(sess: TCsSession; const initialErr: string): Boolean;
var
  email, typedPw, pwFile, err, pwToUse, code, savedEmail, savedPw: string;
  hasPwFile, canResend: Boolean;
  field: Integer; // 0 = email, 1 = password
  stage: Integer; // 0 = credentials, 1 = TOTP code
  key: LongInt;

  procedure Redraw;
  var
    x, y, pwPair: Integer;
    emailShown, pwShown, pwDisplay, codeShown: string;
  begin
    UIErase;
    DrawBar(0, cpHeader, ' tiespace   ·   log in');
    x := 4;
    y := (ScreenRows div 2) - 3;
    if y < 2 then
      y := 2;

    if stage = 1 then
    begin
      DrawText(y, x, cpAccent, 'Two-factor authentication', True);
      codeShown := code + '▏';
      DrawText(y + 2, x, cpText, 'Code:');
      DrawText(y + 2, x + 11, cpText, codeShown);
      DrawText(y + 4, x, cpMeta, 'Enter the 6-digit code from your authenticator app.');
      DrawText(y + 6, x, cpMeta, 'Enter: log in      Esc: back');
    end
    else
    begin
      DrawText(y, x, cpAccent, 'Log in to Cyberspace', True);

      emailShown := email;
      if field = 0 then
        emailShown := emailShown + '▏';
      DrawText(y + 2, x, cpText, 'Email:');
      DrawText(y + 2, x + 11, cpText, emailShown);

      if typedPw <> '' then
      begin
        pwDisplay := StringOfChar('*', Length(typedPw));
        pwPair := cpText;
      end
      else if hasPwFile then
      begin
        pwDisplay := '(from ~/.cs-pw)';
        pwPair := cpMeta;
      end
      else
      begin
        pwDisplay := '';
        pwPair := cpText;
      end;
      pwShown := pwDisplay;
      if field = 1 then
        pwShown := pwShown + '▏';
      DrawText(y + 3, x, cpText, 'Password:');
      DrawText(y + 3, x + 11, pwPair, pwShown);

      DrawText(y + 5, x, cpMeta, 'Enter: log in      Tab: switch field      Esc: quit');
      if hasPwFile then
        DrawText(y + 6, x, cpMeta,
          'Password comes from ~/.cs-pw — leave the field blank to use it.');
      if canResend then
        DrawText(y + 7, x, cpMeta, 'Ctrl+R: resend the verification email');
    end;

    if err <> '' then
      DrawBar(ScreenRows - 1, cpError, ' ' + err)
    else
      DrawBar(ScreenRows - 1, cpStatus, ' ');
    UIRefresh;
  end;

  { Runs sess.Login with whatever credentials/code apply to the current stage;
    handles the TOTP_REQUIRED / EMAIL_NOT_VERIFIED outcomes in one place.
    Returns True once actually logged in. }
  function AttemptLogin(const aEmail, aPw, aCode: string): Boolean;
  begin
    Result := False;
    DrawBar(ScreenRows - 1, cpStatus, ' Logging in…');
    UIRefresh;
    canResend := False;
    try
      if sess.Login(aEmail, aPw, aCode) then
      begin
        SaveLastEmail(aEmail);
        Result := True;
      end
      else
        err := 'Login failed (no token returned).';
    except
      on E: ECsApi do
      begin
        if E.Code = 'TOTP_REQUIRED' then
        begin
          savedEmail := aEmail;
          savedPw := aPw;
          stage := 1;
          code := '';
          err := '';
        end
        else
        begin
          err := '[' + E.Code + '] ' + E.Message;
          canResend := E.Code = 'EMAIL_NOT_VERIFIED';
        end;
      end;
      on E: Exception do
        err := E.Message;
    end;
  end;

begin
  Result := False;
  email := LoadLastEmail;
  typedPw := '';
  hasPwFile := LoadPwFile(pwFile);
  err := initialErr;
  field := 0;
  stage := 0;
  canResend := False;

  repeat
    Redraw;
    key := UIGetKey;
    if (stage = 1) and (key = 27) then
    begin
      stage := 0;
      code := '';
      err := '';
      Continue;
    end;
    case key of
      27:
        Exit(False);
      18: // Ctrl+R
        if canResend and Limiter.Check('verify_resend', err) then
        begin
          DrawBar(ScreenRows - 1, cpStatus, ' Resending…');
          UIRefresh;
          if ResendVerification(sess, err) then
          begin
            Limiter.Note('verify_resend');
            err := '';
            DrawBar(ScreenRows - 1, cpStatus, ' Verification email sent — check your inbox.');
            UIRefresh;
          end;
        end;
      9:
        if stage = 0 then
          field := 1 - field;
      10, 13, KEY_ENTER:
        if stage = 1 then
        begin
          if Trim(code) = '' then
            err := 'Enter the 6-digit code.'
          else if AttemptLogin(savedEmail, savedPw, Trim(code)) then
            Exit(True);
        end
        else if Trim(email) = '' then
          err := 'Enter your email.'
        else
        begin
          if typedPw <> '' then
            pwToUse := typedPw
          else if hasPwFile then
            pwToUse := pwFile
          else
            pwToUse := '';
          if pwToUse = '' then
            err := 'No password: type one, or create ~/.cs-pw.'
          else if AttemptLogin(Trim(email), pwToUse, '') then
            Exit(True);
        end;
      KEY_BACKSPACE, 127, 8:
        if stage = 1 then
        begin
          if code <> '' then
            SetLength(code, Length(code) - 1);
        end
        else if field = 0 then
        begin
          if email <> '' then
            SetLength(email, Length(email) - 1);
        end
        else
        begin
          if typedPw <> '' then
            SetLength(typedPw, Length(typedPw) - 1);
        end;
      keyPaste:
        if stage = 1 then
          code := code + PasteText(False)
        else if field = 0 then
          email := email + PasteText(False)
        else
          typedPw := typedPw + PasteText(False);
    else
      if (key >= 32) and (key < 127) then
      begin
        if stage = 1 then
        begin
          if Length(code) < 6 then
            code := code + Chr(key);
        end
        else if field = 0 then
          email := email + Chr(key)
        else
          typedPw := typedPw + Chr(key);
      end;
    end;
  until False;
end;

end.
