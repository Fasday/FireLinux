program TextInputChecks;

uses
  System.SysUtils, System.Types, System.Diagnostics, FireLinux.Wayland.Platform, FireLinux.Wayland.TextInput,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TTextInputTests = class
  public
    [Test]
    procedure Utf8Offsets;
    [Test]
    procedure SurroundingTextLimit;
    [Test]
    procedure CompositionAndFocus;
  end;

procedure TTextInputTests.Utf8Offsets;
begin
  var State := MakeSurrounding('A你好😀B', 5, 1);
  Assert.IsTrue((State.Cursor = 11) and (State.Anchor = 1), 'UTF-16/UTF-8 indices');
  Assert.IsTrue(Utf8RangeToUtf16(State.Text, 7, 4) = 2, 'Supplementary character range');
  Assert.WillRaise(
    procedure
    begin
      Utf8RangeToUtf16(State.Text, 2, 1);
    end, EArgumentException, 'Split UTF-8 code point rejected');
  Assert.IsTrue(TextPointToOffset('甲乙' + #13#10 + '丙丁', Point(1,1)) = 5, 'Multiline offset');
end;

procedure TTextInputTests.SurroundingTextLimit;
begin
  var State := MakeSurrounding(StringOfChar('漢', 5000), 4999, 4998);
  Assert.IsTrue(State.HasSurrounding and (Length(State.Text) <= 4000) and (State.Cursor <= Length(State.Text)), '4000-byte window');
  State := MakeSurrounding(StringOfChar('漢', 5000), 5000, 0);
  Assert.IsTrue(not State.HasSurrounding, 'Oversized selection not advertised');
end;

procedure TTextInputTests.CompositionAndFocus;
var
  Display: TWlDisplay; Window: TWlWindow; State: TWaylandTextState;
  Watch: TStopwatch; Stage, SecondCalls, Cancels: Integer; Text: string;
  Apply: TProc<TWaylandTextBatch>;
begin
  Stage := 0;
  SecondCalls := 0;
  Cancels := 0;
  Display := WlConnect;
  try
    Assert.IsTrue(Display.HasTextInput, 'Late-bound text input manager/seat');
    Window := TWlWindow.Create(Display, TWlWindowKind.Toplevel, False);
    try
      Text := 'AB'; State := MakeSurrounding(Text,1,1); State.CursorRect := Rect(10,20,11,40);
      Apply := procedure(Batch: TWaylandTextBatch)
        begin
          Inc(Stage);
          case Stage of
            1: Assert.IsTrue(Batch.Preedit = 'ni', 'Preedit batch');
            2: begin Assert.IsTrue((Batch.Commit = '你好😀') and (Batch.Preedit = '新'), 'Commit plus new preedit'); Text := 'A你好😀B'; State := MakeSurrounding(Text,5,5); end;
            3: begin Assert.IsTrue((Batch.BeforeLength = 4) and (Batch.AfterLength = 1), 'Byte deletion'); Text := 'A你好界'; State := MakeSurrounding(Text,4,4); end;
            4: begin Assert.IsTrue(Batch.Commit = '文', 'Stale serial still applies'); Text := Text + '文'; State := MakeSurrounding(Text,5,5); end;
            5: begin Assert.IsTrue(Batch.Commit = '字', 'Matching serial resumes publication'); Text := Text + '字'; State := MakeSurrounding(Text,6,6); end;
            6: begin
              Assert.IsTrue(Batch.Commit = '甲', 'Old control final batch');
              Text := 'Q'; State := MakeSurrounding(Text,1,1); State.CursorRect := Rect(10,20,11,40);
              Display.BeginTextInput(Window, function: TWaylandTextState begin Result := State; end,
                procedure(NewBatch: TWaylandTextBatch)
                begin
                  Inc(SecondCalls); Assert.IsTrue(NewBatch.Commit = '新', 'Old response discarded on control switch');
                  Text := Text + NewBatch.Commit; State := MakeSurrounding(Text,2,2); State.CursorRect := Rect(10,20,11,40);
                end, procedure begin Inc(Cancels); end);
            end;
          else Assert.Fail('Unexpected batch for first control');
          end;
          State.CursorRect := Rect(10+Stage,20,11+Stage,40);
        end;
      Display.BeginTextInput(Window, function: TWaylandTextState begin Result := State; end,
        Apply, procedure begin Inc(Cancels); end);
      Watch := TStopwatch.StartNew;
      while (SecondCalls = 0) and (Watch.ElapsedMilliseconds < 5000) do Display.ProcessEvents(20);
      for var I := 1 to 10 do Display.ProcessEvents(10);
      Assert.IsTrue((Stage = 6) and (SecondCalls = 1) and (Text = 'Q新') and (Cancels >= 2), 'Focus switch and leave lifecycle');
      Display.EndTextInput(Window);
    finally Window.Free; end;
  finally WlDisconnect; end;
end;

begin
  RunFixture(TTextInputTests);
end.
