unit CsTarot;

(* Tarot readings (API 1.0.0 REST surface) -- a three-card (past/present/future)
   draw, distinct from the cIRC /tarot chat command. A list of your past
   readings; c draws a new one (optional question); Enter reads one in full,
   with i viewing any card art and d deleting it. *)

{$mode objfpc}{$H+}

interface

uses
  CsSession;

procedure RunTarot(sess: TCsSession);

implementation

uses
  SysUtils, ncurses, CsUI, CsModels, CsApi, CsRateLimit, CsImage;

const
  PAGE = 20;

procedure Push(var arr: TTextLines; const s: string);
begin
  SetLength(arr, Length(arr) + 1);
  arr[High(arr)] := s;
end;

{ First non-empty line of a question, for a list row. }
function QuestionSummary(const r: TTarotReading): string;
begin
  if Trim(r.Question) <> '' then
    Result := Trim(r.Question)
  else
    Result := '(no question)';
end;

function CardHeader(const c: TTarotCard): string;
var
  pos: string;
begin
  if c.Position <> '' then
    pos := UpperCase(c.Position) + '  '
  else
    pos := '';
  Result := pos + c.Name;
  if c.Reversed then
    Result := Result + ' (reversed)';
end;

function CardKeywords(const c: TTarotCard): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(c.Keywords) do
  begin
    if Result <> '' then
      Result := Result + ' · ';
    Result := Result + c.Keywords[i];
  end;
end;

function ReadingBodyLines(const r: TTarotReading): TTextLines;
var
  textW, i, j: Integer;
  wrapped: TTextLines;
  kw: string;
begin
  SetLength(Result, 0);
  textW := ScreenCols - 2;
  if textW < 8 then
    textW := 8;
  if Trim(r.Question) <> '' then
  begin
    wrapped := WrapText('Q: ' + Trim(r.Question), textW);
    for i := 0 to High(wrapped) do
      Push(Result, wrapped[i]);
    Push(Result, '');
  end;
  Push(Result, 'drawn ' + RelativeTime(r.CreatedAt));
  Push(Result, HLine(textW));
  for i := 0 to High(r.Cards) do
  begin
    if i > 0 then
      Push(Result, '');
    Push(Result, CardHeader(r.Cards[i]));
    if Trim(r.Cards[i].Fortune) <> '' then
    begin
      wrapped := WrapText(r.Cards[i].Fortune, textW);
      for j := 0 to High(wrapped) do
        Push(Result, wrapped[j]);
    end;
    kw := CardKeywords(r.Cards[i]);
    if kw <> '' then
      Push(Result, '~ ' + kw);
    if Trim(r.Cards[i].Meaning) <> '' then
    begin
      Push(Result, '');
      wrapped := WrapText(r.Cards[i].Meaning, textW);
      for j := 0 to High(wrapped) do
        Push(Result, wrapped[j]);
    end;
  end;
end;

function CardImages(const r: TTarotReading): TImageRefs;
var
  i: Integer;
begin
  SetLength(Result, 0);
  for i := 0 to High(r.Cards) do
    if r.Cards[i].Image <> '' then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)].Alt := r.Cards[i].Name;
      Result[High(Result)].Url := r.Cards[i].Image;
    end;
end;

{ Reads one reading; i views card art, d deletes (with confirmation). Returns
  True if the reading was deleted (the list should refresh). }
function RunTarotReadingView(sess: TCsSession; const r: TTarotReading): Boolean;
var
  body: TTextLines;
  images: TImageRefs;
  top, visible, maxTop, key, i, idx: Integer;
  err, derr: string;
begin
  Result := False;
  err := '';
  body := ReadingBodyLines(r);
  images := CardImages(r);
  top := 0;
  repeat
    visible := ScreenRows - 2;
    if visible < 1 then
      visible := 1;
    maxTop := High(body) - visible + 1;
    if maxTop < 0 then
      maxTop := 0;
    if top > maxTop then
      top := maxTop;
    if top < 0 then
      top := 0;
    UIErase;
    DrawBar(0, cpHeader, ' tarot reading');
    for i := 0 to visible - 1 do
    begin
      idx := top + i;
      if idx <= High(body) then
        DrawText(1 + i, 1, cpText, body[idx]);
    end;
    if err <> '' then
      DrawBar(ScreenRows - 1, cpError, ' ' + err)
    else if Length(images) > 0 then
      DrawBar(ScreenRows - 1, cpStatus, ' i cards · d delete · j/k scroll · q back')
    else
      DrawBar(ScreenRows - 1, cpStatus, ' d delete · j/k scroll · q back');
    UIRefresh;
    key := UIGetKey;
    if err <> '' then
      err := '';
    case key of
      Ord('q'), 27, Ord('h'), KEY_LEFT, KEY_BACKSPACE, 127:
        Break;
      Ord('j'), KEY_DOWN:
        if top < maxTop then
          Inc(top);
      Ord('k'), KEY_UP:
        if top > 0 then
          Dec(top);
      KEY_NPAGE:
        top := top + visible;
      KEY_PPAGE:
        top := top - visible;
      Ord('g'), KEY_HOME:
        top := 0;
      Ord('G'), KEY_END:
        top := maxTop;
      Ord('i'):
        if Length(images) > 0 then
          ViewImages(images);
      Ord('d'):
        if UIConfirm('Delete this reading?') then
        begin
          if DeleteTarotReading(sess, r.Id, derr) then
          begin
            Result := True;
            Break;
          end
          else
            err := 'Delete failed: ' + derr;
        end;
    end;
  until False;
end;

{ Draws a new reading: an optional question, then POST /v1/tarot. }
procedure DrawReading(sess: TCsSession; out reading: TTarotReading; out err: string);
var
  question, lerr: string;
begin
  question := '';
  if UIConfirm('Add a question for the reading?') then
    if not UIPromptLine('Question (max 280 chars, Esc to skip):', question) then
      question := '';
  if not Limiter.Check('tarot', lerr) then
  begin
    err := lerr;
    Exit;
  end;
  if CreateTarotReading(sess, question, reading, err) then
    Limiter.Note('tarot');
end;

procedure RunTarot(sess: TCsSession);
var
  readings: TTarotReadingArray;
  cursor, nextCursor, err: string;
  sel, top, visible, key: Integer;
  newReading: TTarotReading;

  procedure LoadMore(reset: Boolean);
  var
    page: TTarotReadingArray;
    oldLen, k: Integer;
  begin
    if reset then
    begin
      FetchTarotReadings(sess, '', readings, nextCursor, err);
      cursor := nextCursor;
      sel := 0;
      top := 0;
    end
    else
    begin
      if cursor = '' then
        Exit;
      FetchTarotReadings(sess, cursor, page, nextCursor, err);
      oldLen := Length(readings);
      SetLength(readings, oldLen + Length(page));
      for k := 0 to High(page) do
        readings[oldLen + k] := page[k];
      cursor := nextCursor;
    end;
  end;

  procedure RenderRow(y: Integer; const r: TTarotReading; selected: Boolean);
  var
    left, right: string;
    rightW, rightX, leftW: Integer;
  begin
    left := QuestionSummary(r);
    right := RelativeTime(r.CreatedAt);
    rightW := VisibleWidth(right);
    rightX := ScreenCols - rightW - 1;
    leftW := rightX - 3;
    if leftW < 4 then
      leftW := 4;
    if selected then
    begin
      DrawBar(y, cpSelect, '');
      DrawText(y, 0, cpSelect, '›');
      DrawText(y, 2, cpSelect, PadOrTrunc(left, leftW));
      if rightX > 0 then
        DrawText(y, rightX, cpSelect, right);
    end
    else
    begin
      DrawText(y, 2, cpText, PadOrTrunc(left, leftW));
      if rightX > 0 then
        DrawText(y, rightX, cpMeta, right);
    end;
  end;

  procedure Redraw;
  var
    i, idx: Integer;
    more: string;
  begin
    visible := ScreenRows - 2;
    if visible < 1 then
      visible := 1;
    if sel < 0 then
      sel := 0;
    if sel > High(readings) then
      sel := High(readings);
    if sel < top then
      top := sel;
    if sel >= top + visible then
      top := sel - visible + 1;
    if top < 0 then
      top := 0;
    UIErase;
    DrawBar(0, cpHeader, ' tiespace   ·   tarot');
    for i := 0 to visible - 1 do
    begin
      idx := top + i;
      if idx <= High(readings) then
        RenderRow(1 + i, readings[idx], idx = sel);
    end;
    if err <> '' then
      DrawBar(ScreenRows - 1, cpError, ' ' + err + '    (r retry · q back)')
    else if Length(readings) = 0 then
      DrawBar(ScreenRows - 1, cpStatus, ' no readings yet · c draw · r reload · q back')
    else
    begin
      if cursor <> '' then
        more := ' · more below'
      else
        more := '';
      DrawBar(ScreenRows - 1, cpStatus,
        Format(' %d/%d%s   ·   Enter read · c draw · d delete · r reload · q back',
        [sel + 1, Length(readings), more]));
    end;
    UIRefresh;
  end;

begin
  err := '';
  LoadMore(True);
  repeat
    Redraw;
    key := UIGetKey;
    if (key <> Ord('r')) and (err <> '') then
      err := '';
    case key of
      Ord('q'), 27, Ord('h'), KEY_LEFT, KEY_BACKSPACE, 127:
        Break;
      Ord('j'), KEY_DOWN:
        if sel < High(readings) then
        begin
          Inc(sel);
          if (cursor <> '') and (sel > High(readings) - 3) then
            LoadMore(False);
        end;
      Ord('k'), KEY_UP:
        if sel > 0 then
          Dec(sel);
      KEY_NPAGE:
        begin
          sel := sel + visible;
          if (cursor <> '') and (sel > High(readings) - 3) then
            LoadMore(False);
          if sel > High(readings) then
            sel := High(readings);
        end;
      KEY_PPAGE:
        sel := sel - visible;
      Ord('g'):
        sel := 0;
      Ord('G'):
        begin
          if cursor <> '' then
            LoadMore(False);
          sel := High(readings);
        end;
      Ord('c'):
        begin
          DrawReading(sess, newReading, err);
          if err = '' then
          begin
            RunTarotReadingView(sess, newReading);
            LoadMore(True);
          end;
        end;
      Ord('d'):
        if (sel >= 0) and (sel <= High(readings)) then
          if UIConfirm('Delete this reading?') then
          begin
            if DeleteTarotReading(sess, readings[sel].Id, err) then
              LoadMore(True)
            else
              err := 'Delete failed: ' + err;
          end;
      Ord('r'):
        begin
          err := '';
          LoadMore(True);
        end;
      10, 13, KEY_ENTER:
        if (sel >= 0) and (sel <= High(readings)) then
          if RunTarotReadingView(sess, readings[sel]) then
            LoadMore(True);
    end;
  until False;
end;

end.
