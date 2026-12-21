object Mat_Form: TMat_Form
  Left = 0
  Top = 0
  Caption = #29289#26009#26723#26696
  ClientHeight = 660
  ClientWidth = 1040
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1040
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 8
      Width = 120
      Height = 28
      Caption = #29289#26009#26723#26696
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -20
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblHint: TLabel
      Left = 16
      Top = 40
      Width = 1000
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#32500#25252#20840#37096#29983#20135#29289#26009#65288#25104#21697' / '#21322#25104#21697' / '#21407#26448#26009' / '#36741#26009#65289#12290#28857#24038#20391#34892#26597#30475#26126#32454#65292#28857#8220#26032#22686#8221#24405#20837#26032#21697#31181#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 630
    Width = 1040
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblStatus: TLabel
      Left = 0
      Top = 0
      Width = 1040
      Height = 30
      Align = alClient
      AlignWithMargins = True
      Margins.Left = 12
      Margins.Top = 5
      Margins.Right = 12
      Margins.Bottom = 5
      AutoSize = False
      Caption = #23601#32490
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
  end
  object pnlList: TPanel
    Left = 0
    Top = 64
    Width = 580
    Height = 566
    Align = alLeft
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 2
    object sgList: TStringGrid
      Left = 12
      Top = 12
      Width = 556
      Height = 542
      Align = alClient
      ColCount = 9
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgListSelectCell
      ColWidths = (
        90
        150
        80
        70
        60
        50
        90
        80
        50)
    end
  end
  object pnlEdit: TPanel
    Left = 580
    Top = 64
    Width = 460
    Height = 566
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object lblCode: TLabel
      Left = 12
      Top = 1
      Width = 70
      Height = 17
      Caption = #32534#30721
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblName: TLabel
      Left = 12
      Top = 49
      Width = 70
      Height = 17
      Caption = #21517#31216
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblSpec: TLabel
      Left = 12
      Top = 97
      Width = 70
      Height = 17
      Caption = #35268#26684
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblUnit: TLabel
      Left = 12
      Top = 145
      Width = 70
      Height = 17
      Caption = #21333#20301
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblKind: TLabel
      Left = 12
      Top = 193
      Width = 70
      Height = 17
      Caption = #29289#26009#31867#22411
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblSrc: TLabel
      Left = 12
      Top = 241
      Width = 70
      Height = 17
      Caption = #20379#24212#26469#28304
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblCost: TLabel
      Left = 12
      Top = 289
      Width = 70
      Height = 17
      Caption = #26631#20934#25104#26412
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblLow: TLabel
      Left = 12
      Top = 337
      Width = 70
      Height = 17
      Caption = #23433#20840#24211#23384
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblMemo: TLabel
      Left = 12
      Top = 385
      Width = 70
      Height = 17
      Caption = #22791#27880
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object edCode: TEdit
      Left = 12
      Top = 22
      Width = 410
      Height = 25
      TabOrder = 0
    end
    object edName: TEdit
      Left = 12
      Top = 70
      Width = 410
      Height = 25
      TabOrder = 1
    end
    object edSpec: TEdit
      Left = 12
      Top = 118
      Width = 410
      Height = 25
      TabOrder = 2
    end
    object edUnit: TEdit
      Left = 12
      Top = 166
      Width = 410
      Height = 25
      TabOrder = 3
    end
    object cbKind: TComboBox
      Left = 12
      Top = 214
      Width = 410
      Height = 25
      Style = csDropDownList
      TabOrder = 4
    end
    object cbSrc: TComboBox
      Left = 12
      Top = 262
      Width = 410
      Height = 25
      Style = csDropDownList
      TabOrder = 5
    end
    object edCost: TEdit
      Left = 12
      Top = 310
      Width = 410
      Height = 25
      TabOrder = 6
    end
    object edLow: TEdit
      Left = 12
      Top = 358
      Width = 410
      Height = 25
      TabOrder = 7
    end
    object meMemo: TMemo
      Left = 12
      Top = 406
      Width = 410
      Height = 58
      ScrollBars = ssVertical
      TabOrder = 8
    end
    object chkEnabled: TCheckBox
      Left = 12
      Top = 472
      Width = 120
      Height = 20
      Caption = #21551#29992
      TabOrder = 9
    end
    object btnNew: TButton
      Left = 12
      Top = 500
      Width = 110
      Height = 34
      Caption = #26032#22686
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 10
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 132
      Top = 500
      Width = 110
      Height = 34
      Caption = #20445#23384
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 11
      OnClick = btnSaveClick
    end
    object btnToggle: TButton
      Left = 252
      Top = 500
      Width = 110
      Height = 34
      Caption = #20572#29992' / '#21551#29992
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      TabOrder = 12
      OnClick = btnToggleClick
    end
  end
end
