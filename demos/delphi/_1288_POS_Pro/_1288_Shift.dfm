object Shift_Form: TShift_Form
  Left = 0
  Top = 0
  Caption = #20132#29677#23545#36134
  ClientHeight = 660
  ClientWidth = 1180
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1180
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = 15921906
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 16
      Width = 100
      Height = 24
      Caption = #20132#29677#23545#36134
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblFloatCap: TLabel
      Left = 150
      Top = 22
      Width = 50
      Height = 17
      Caption = #22791#29992#37329
    end
    object lblCashCap: TLabel
      Left = 360
      Top = 22
      Width = 40
      Height = 17
      Caption = #28857#38046
    end
    object edFloat: TEdit
      Left = 206
      Top = 18
      Width = 80
      Height = 26
      TabOrder = 0
      Text = '0'
    end
    object btnOpen: TButton
      Left = 292
      Top = 17
      Width = 56
      Height = 28
      Caption = #24320#29677
      TabOrder = 1
      OnClick = btnOpenClick
    end
    object edCash: TEdit
      Left = 404
      Top = 18
      Width = 90
      Height = 26
      TabOrder = 2
      Text = '0'
    end
    object btnClose: TButton
      Left = 500
      Top = 17
      Width = 120
      Height = 28
      Caption = #20132#29677#24182#26680#23545
      TabOrder = 3
      OnClick = btnCloseClick
    end
    object btnRefresh: TButton
      Left = 800
      Top = 17
      Width = 110
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #21047#26032
      TabOrder = 4
      OnClick = btnRefreshClick
    end
    object btnCloseForm: TButton
      Left = 920
      Top = 17
      Width = 100
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 5
      OnClick = btnCloseFormClick
    end
  end
  object pnlRight: TPanel
    Left = 780
    Top = 64
    Width = 400
    Height = 596
    Align = alRight
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblMemoCap: TLabel
      Left = 16
      Top = 10
      Width = 120
      Height = 18
      Caption = #23545#36134#26126#32454
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object memo: TMemo
      Left = 16
      Top = 36
      Width = 368
      Height = 540
      Font.Charset = GB2312_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 0
    end
  end
  object pnlGrid: TPanel
    Left = 0
    Top = 64
    Width = 780
    Height = 596
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object sg: TStringGrid
      Left = 0
      Top = 0
      Width = 780
      Height = 596
      Align = alClient
      ColCount = 11
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgSelectCell
      ColWidths = (
        100
        90
        70
        60
        60
        70
        50
        70
        60
        70
        60)
    end
  end
end
