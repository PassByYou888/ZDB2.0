object Trace_Form: TTrace_Form
  Left = 0
  Top = 0
  Caption = #25209#27425#36861#28335
  ClientHeight = 700
  ClientWidth = 1240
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
    Width = 1240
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
      Width = 140
      Height = 28
      Caption = #25209#27425#36861#28335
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
      Width = 1200
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#25353#25209#27425#21495#25110#21333#21495#26597#19968#20214#29289#26009#36208#36807#21738#20960#24352#21333#12290#26816#39564#21333#30340#25209#27425#36890#36807#23427#30340#26469#28304#21333#21495#25346#21040#39046#26009#12289#20837#24211#12289#22806#21327#30340#23454#38469#27969#27700#19978#65307#26597#19981#21040#23601#30041#31354#65292#19981#29468#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlBar: TPanel
    Left = 0
    Top = 64
    Width = 1240
    Height = 46
    Align = alTop
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblKey: TLabel
      Left = 16
      Top = 14
      Width = 60
      Height = 17
      Caption = #25209#27425'/'#21333#21495
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblKind: TLabel
      Left = 396
      Top = 14
      Width = 60
      Height = 17
      Caption = #27969#27700#31867#22411
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object edKey: TEdit
      Left = 84
      Top = 10
      Width = 300
      Height = 25
      TabOrder = 0
      OnKeyPress = edKeyKeyPress
    end
    object cbKind: TComboBox
      Left = 462
      Top = 10
      Width = 150
      Height = 25
      Style = csDropDownList
      TabOrder = 1
      OnChange = cbKindChange
    end
    object btnFind: TButton
      Left = 626
      Top = 8
      Width = 100
      Height = 30
      Caption = #26597#35810
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 2
      OnClick = btnFindClick
    end
    object btnClear: TButton
      Left = 736
      Top = 8
      Width = 100
      Height = 30
      Caption = #28165#31354#26465#20214
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 3
      OnClick = btnClearClick
    end
    object lblRange: TLabel
      Left = 856
      Top = 14
      Width = 360
      Height = 17
      AutoSize = False
      Caption = #33539#22260#65306#20840#37096#27969#27700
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
    Top = 670
    Width = 1240
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 2
    object lblStatus: TLabel
      Left = 0
      Top = 0
      Width = 1240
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
  object pnlLeft: TPanel
    Left = 0
    Top = 110
    Width = 820
    Height = 560
    Align = alLeft
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object sgFlow: TStringGrid
      Left = 12
      Top = 12
      Width = 796
      Height = 300
      Align = alClient
      ColCount = 8
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      ColWidths = (
        88
        66
        108
        92
        148
        48
        70
        78)
    end
    object lblQc: TLabel
      Left = 12
      Top = 312
      Width = 796
      Height = 24
      Align = alBottom
      AutoSize = False
      Caption = '  '#19982#36825#20123#21333#21495#30456#20851#30340#26816#39564#35760#24405
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
    object sgQc: TStringGrid
      Left = 12
      Top = 336
      Width = 796
      Height = 212
      Align = alBottom
      ColCount = 8
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 2
      ColWidths = (
        84
        66
        104
        92
        156
        56
        56
        56)
    end
  end
  object pnlSum: TPanel
    Left = 820
    Top = 110
    Width = 420
    Height = 560
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 4
    object lblSum: TLabel
      Left = 12
      Top = 12
      Width = 396
      Height = 24
      Align = alTop
      AutoSize = False
      Caption = '  '#25353#29289#26009#27719#24635#65306#36827#12289#20986#19982#32467#23384#37329#39069
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
    object sgSum: TStringGrid
      Left = 12
      Top = 36
      Width = 396
      Height = 512
      Align = alClient
      ColCount = 4
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 1
      ColWidths = (
        150
        70
        70
        84)
    end
  end
end
