object Plan_Form: TPlan_Form
  Left = 0
  Top = 0
  Caption = 'MRP '#36816#31639#21488
  ClientHeight = 720
  ClientWidth = 1100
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
    Width = 1100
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
      Width = 160
      Height = 28
      Caption = 'MRP '#36816#31639#21488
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
      Width = 1060
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#29289#26009#38656#27714#35745#21010#12290#22635#25104#21697#38656#27714' '#8594' '#36816#34892' MRP '#23637#24320#22810#23618' BOM '#8594' '#29983#25104#35745#21010#35746#21333#65288#33609#31295#65289#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlReq: TPanel
    Left = 0
    Top = 64
    Width = 1100
    Height = 190
    Align = alTop
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblReqCap: TLabel
      Left = 12
      Top = 6
      Width = 300
      Height = 20
      Caption = #38656#27714#24405#20837#65288#29289#26009#32534#30721' + '#38656#27714#25968#37327#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblDueCap: TLabel
      Left = 680
      Top = 6
      Width = 60
      Height = 17
      Caption = #35745#21010#20132#26399
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblNote: TLabel
      Left = 680
      Top = 58
      Width = 396
      Height = 58
      AutoSize = False
      Caption = #35828#26126#65306#20928#38656#27714' = '#27611#38656#27714' '#8722' '#24211#23384' '#8722' '#22312#21046#12290#33258#21046#20214#32487#32493#21521#19979#23637#24320' BOM'#65292#37319#36141#20214#24314#35758#37319#36141#12290#29983#25104#35746#21333#21518#38656#21040#24405#20837#21488#26680#23545#20877#19979#36798#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object sgReq: TStringGrid
      Left = 12
      Top = 26
      Width = 652
      Height = 152
      ColCount = 4
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 9
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goEditing]
      TabOrder = 0
      OnSetEditText = sgReqSetEditText
      ColWidths = (
        36
        120
        100
        300)
    end
    object edDue: TEdit
      Left = 680
      Top = 26
      Width = 120
      Height = 25
      TabOrder = 1
    end
    object btnRun: TButton
      Left = 680
      Top = 126
      Width = 140
      Height = 38
      Caption = #36816#34892' MRP'
      Font.Charset = GB2312_CHARSET
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 2
      OnClick = btnRunClick
    end
    object btnExec: TButton
      Left = 830
      Top = 126
      Width = 160
      Height = 38
      Caption = #29983#25104#35745#21010#35746#21333
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 3
      OnClick = btnExecClick
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 690
    Width = 1100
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
      Width = 1100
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
  object pnlRes: TPanel
    Left = 0
    Top = 254
    Width = 1100
    Height = 436
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object lblResCap: TLabel
      Left = 12
      Top = 12
      Width = 1076
      Height = 22
      Align = alTop
      Caption = #36816#31639#32467#26524
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object sgPlan: TStringGrid
      Left = 12
      Top = 34
      Width = 1076
      Height = 390
      Align = alClient
      ColCount = 8
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      ColWidths = (
        44
        200
        80
        80
        70
        80
        110
        300)
    end
  end
end
