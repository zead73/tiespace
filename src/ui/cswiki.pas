unit CsWiki;

(* Site wiki (API 1.0.0): a read-only page list, markdown page view, and
   revision history. Editing happens on the website, not here. *)

{$mode objfpc}{$H+}

interface

uses
  CsSession;

procedure RunWiki(sess: TCsSession);

implementation

uses
  SysUtils, ncurses, CsUI, CsModels, CsApi, CsMarkdown;

const
  PAGE = 25;

{ A scrollable markdown body, drawn with styled runs (bold/italic/links/etc). }
procedure PageMarkdown(const headerBar, statusHint, content: string);
var
  lines: TStyleLines;
  top, visible, maxTop, key, i, idx, textW: Integer;
begin
  textW := ScreenCols - 2;
  if textW < 8 then
    textW := 8;
  lines := RenderMarkdown(content, textW);
  top := 0;
  repeat
    visible := ScreenRows - 2;
    if visible < 1 then
      visible := 1;
    maxTop := High(lines) - visible + 1;
    if maxTop < 0 then
      maxTop := 0;
    if top > maxTop then
      top := maxTop;
    if top < 0 then
      top := 0;
    UIErase;
    DrawBar(0, cpHeader, headerBar);
    for i := 0 to visible - 1 do
    begin
      idx := top + i;
      if idx <= High(lines) then
        DrawRuns(1 + i, 1, lines[idx]);
    end;
    DrawBar(ScreenRows - 1, cpStatus, statusHint);
    UIRefresh;
    key := UIGetKey;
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
    end;
  until False;
end;

procedure ShowRevision(sess: TCsSession; const slug: string; rev: Integer;
  const content: string);
begin
  PageMarkdown(' wiki · ' + slug + ' · revision ' + IntToStr(rev),
    ' j/k scroll · g/G top/bottom · q back', content);
end;

procedure RunWikiRevisions(sess: TCsSession; const slug: string);
var
  revs: TWikiRevisionArray;
  cursor, nextCursor, err: string;
  sel, top, visible, key: Integer;

  procedure LoadMore(reset: Boolean);
  var
    page: TWikiRevisionArray;
    oldLen, k: Integer;
  begin
    if reset then
    begin
      FetchWikiRevisions(sess, slug, '', revs, nextCursor, err);
      cursor := nextCursor;
      sel := 0;
      top := 0;
    end
    else
    begin
      if cursor = '' then
        Exit;
      FetchWikiRevisions(sess, slug, cursor, page, nextCursor, err);
      oldLen := Length(revs);
      SetLength(revs, oldLen + Length(page));
      for k := 0 to High(page) do
        revs[oldLen + k] := page[k];
      cursor := nextCursor;
    end;
  end;

  procedure RenderRow(y: Integer; const r: TWikiRevision; selected: Boolean);
  var
    left, right: string;
    rightW, rightX, leftW: Integer;
  begin
    left := 'rev ' + IntToStr(r.RevisionNumber) + '   @' + r.AuthorUsername;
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
  begin
    visible := ScreenRows - 2;
    if visible < 1 then
      visible := 1;
    if sel < 0 then
      sel := 0;
    if sel > High(revs) then
      sel := High(revs);
    if sel < top then
      top := sel;
    if sel >= top + visible then
      top := sel - visible + 1;
    if top < 0 then
      top := 0;
    UIErase;
    DrawBar(0, cpHeader, ' wiki · ' + slug + ' · revisions');
    for i := 0 to visible - 1 do
    begin
      idx := top + i;
      if idx <= High(revs) then
        RenderRow(1 + i, revs[idx], idx = sel);
    end;
    if err <> '' then
      DrawBar(ScreenRows - 1, cpError, ' ' + err + '    (q back)')
    else if Length(revs) = 0 then
      DrawBar(ScreenRows - 1, cpStatus, ' no revisions   ·   q back')
    else
      DrawBar(ScreenRows - 1, cpStatus,
        Format(' %d/%d   ·   j/k · Enter view · q back', [sel + 1, Length(revs)]));
    UIRefresh;
  end;

begin
  err := '';
  LoadMore(True);
  repeat
    Redraw;
    key := UIGetKey;
    case key of
      Ord('q'), 27, Ord('h'), KEY_LEFT, KEY_BACKSPACE, 127:
        Break;
      Ord('j'), KEY_DOWN:
        if sel < High(revs) then
        begin
          Inc(sel);
          if (cursor <> '') and (sel > High(revs) - 3) then
            LoadMore(False);
        end;
      Ord('k'), KEY_UP:
        if sel > 0 then
          Dec(sel);
      KEY_NPAGE:
        begin
          sel := sel + visible;
          if (cursor <> '') and (sel > High(revs) - 3) then
            LoadMore(False);
          if sel > High(revs) then
            sel := High(revs);
        end;
      KEY_PPAGE:
        sel := sel - visible;
      Ord('g'):
        sel := 0;
      Ord('G'):
        sel := High(revs);
      10, 13, KEY_ENTER:
        if (sel >= 0) and (sel <= High(revs)) then
          ShowRevision(sess, slug, revs[sel].RevisionNumber, revs[sel].Content);
    end;
  until False;
end;

procedure RunWikiPage(sess: TCsSession; const p: TWikiPage);
var
  lines: TStyleLines;
  top, visible, maxTop, key, i, idx, textW: Integer;
begin
  textW := ScreenCols - 2;
  if textW < 8 then
    textW := 8;
  lines := RenderMarkdown(p.Content, textW);
  top := 0;
  repeat
    visible := ScreenRows - 2;
    if visible < 1 then
      visible := 1;
    maxTop := High(lines) - visible + 1;
    if maxTop < 0 then
      maxTop := 0;
    if top > maxTop then
      top := maxTop;
    if top < 0 then
      top := 0;
    UIErase;
    DrawBar(0, cpHeader, ' wiki · ' + p.Title);
    for i := 0 to visible - 1 do
    begin
      idx := top + i;
      if idx <= High(lines) then
        DrawRuns(1 + i, 1, lines[idx]);
    end;
    DrawBar(ScreenRows - 1, cpStatus,
      ' j/k scroll · g/G top/bottom · v revisions · q back');
    UIRefresh;
    key := UIGetKey;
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
      Ord('v'):
        RunWikiRevisions(sess, p.Slug);
    end;
  until False;
end;

{ ----- The wiki page list --------------------------------------------------- }

procedure RunWiki(sess: TCsSession);
var
  pages: TWikiPageArray;
  cursor, nextCursor, err: string;
  sel, top, visible, key: Integer;
  full: TWikiPage;
  ferr: string;

  procedure LoadMore(reset: Boolean);
  var
    page: TWikiPageArray;
    oldLen, k: Integer;
  begin
    if reset then
    begin
      FetchWikiList(sess, '', pages, nextCursor, err);
      cursor := nextCursor;
      sel := 0;
      top := 0;
    end
    else
    begin
      if cursor = '' then
        Exit;
      FetchWikiList(sess, cursor, page, nextCursor, err);
      oldLen := Length(pages);
      SetLength(pages, oldLen + Length(page));
      for k := 0 to High(page) do
        pages[oldLen + k] := page[k];
      cursor := nextCursor;
    end;
  end;

  procedure RenderRow(y: Integer; const p: TWikiPage; selected: Boolean);
  var
    left, right: string;
    rightW, rightX, leftW: Integer;
  begin
    left := p.Title;
    right := RelativeTime(p.UpdatedAt);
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
    if sel > High(pages) then
      sel := High(pages);
    if sel < top then
      top := sel;
    if sel >= top + visible then
      top := sel - visible + 1;
    if top < 0 then
      top := 0;
    UIErase;
    DrawBar(0, cpHeader, ' tiespace   ·   wiki');
    for i := 0 to visible - 1 do
    begin
      idx := top + i;
      if idx <= High(pages) then
        RenderRow(1 + i, pages[idx], idx = sel);
    end;
    if err <> '' then
      DrawBar(ScreenRows - 1, cpError, ' ' + err + '    (r retry · q back)')
    else if Length(pages) = 0 then
      DrawBar(ScreenRows - 1, cpStatus, ' no wiki pages   ·   r reload · q back')
    else
    begin
      if cursor <> '' then
        more := ' · more below'
      else
        more := '';
      DrawBar(ScreenRows - 1, cpStatus,
        Format(' %d/%d%s   ·   Enter open · r reload · q back',
        [sel + 1, Length(pages), more]));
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
        if sel < High(pages) then
        begin
          Inc(sel);
          if (cursor <> '') and (sel > High(pages) - 3) then
            LoadMore(False);
        end;
      Ord('k'), KEY_UP:
        if sel > 0 then
          Dec(sel);
      KEY_NPAGE:
        begin
          sel := sel + visible;
          if (cursor <> '') and (sel > High(pages) - 3) then
            LoadMore(False);
          if sel > High(pages) then
            sel := High(pages);
        end;
      KEY_PPAGE:
        sel := sel - visible;
      Ord('g'):
        sel := 0;
      Ord('G'):
        begin
          if cursor <> '' then
            LoadMore(False);
          sel := High(pages);
        end;
      Ord('r'):
        begin
          err := '';
          LoadMore(True);
        end;
      10, 13, KEY_ENTER:
        if (sel >= 0) and (sel <= High(pages)) then
        begin
          if FetchWikiPage(sess, pages[sel].Slug, full, ferr) then
            RunWikiPage(sess, full)
          else
            err := ferr;
        end;
    end;
  until False;
end;

end.
