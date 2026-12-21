object CardBookForm: TCardBookForm
  Left = 0
  Top = 0
  Caption = #21517#29255#31807
  ClientHeight = 720
  ClientWidth = 1020
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  OldCreateOrder = False
  Position = poScreenCenter
  Constraints.MinHeight = 700
  Constraints.MinWidth = 1028
  OnCreate = FormCreate
  OnClose = FormClose
  OnResize = FormResize
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1020
    Height = 122
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 24
      Top = 14
      Width = 300
      Height = 34
      Caption = #21517#29255#31807
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblPain: TLabel
      Left = 24
      Top = 58
      Width = 960
      Height = 24
      AutoSize = False
      Caption = #19968#20010#20154#25442#36807#20844#21496#65292#21517#29255#19978#30340#20844#21496#23601#21464#20102#65292#12300#22312#21738#23478#20844#21496#35748#35782#30340#12301#20063#36319#30528#20002#20102#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGray
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblRule: TLabel
      Left = 24
      Top = 88
      Width = 960
      Height = 22
      AutoSize = False
      Caption = #24590#20040#29992#65306#9312' '#24314#36134#21457#21345#12288#9313' '#36755#20837#20851#38190#35789#25214#20154#12288#9314' '#25442#20844#21496#65288#26087#20844#21496#36827#20851#31995#34920#65289#12288#9315' '#26597#37325#12288#9316' '#23548#20986' vCard'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clNavy
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 122
    Width = 1020
    Height = 62
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 1
    object btnSeed: TButton
      Left = 24
      Top = 10
      Width = 150
      Height = 38
      Caption = #9312' '#24314#36134#21457#21345
      TabOrder = 0
      OnClick = On_Seed
    end
    object edtSearch: TEdit
      Left = 182
      Top = 13
      Width = 148
      Height = 32
      TabOrder = 1
      Text = #20113#22270
    end
    object btnSearch: TButton
      Left = 338
      Top = 10
      Width = 110
      Height = 38
      Caption = #9313' '#25214#20154
      TabOrder = 2
      OnClick = On_Search
    end
    object btnMove: TButton
      Left = 456
      Top = 10
      Width = 140
      Height = 38
      Caption = #9314' '#25442#20844#21496
      TabOrder = 3
      OnClick = On_Move
    end
    object btnDup: TButton
      Left = 604
      Top = 10
      Width = 120
      Height = 38
      Caption = #9315' '#26597#37325
      TabOrder = 4
      OnClick = On_Dup
    end
    object btnExport: TButton
      Left = 732
      Top = 10
      Width = 120
      Height = 38
      Caption = #9316' '#23548#20986
      Default = True
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 5
      OnClick = On_Export
    end
    object lblHint: TLabel
      Left = 862
      Top = 12
      Width = 152
      Height = 40
      Anchors = [akTop, akRight]
      AutoSize = True
      Caption = #28857#19968#34892#65292#30475#25972#24352#21345
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGray
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object sbStatus: TStatusBar
    Left = 0
    Top = 692
    Width = 1020
    Height = 28
    Align = alBottom
    Panels = <>
    SimplePanel = True
  end
  object pnlCard: TPanel
    Left = 690
    Top = 184
    Width = 330
    Height = 517
    Align = alRight
    AlignWithMargins = True
    BevelOuter = bvNone
    Color = 15328744
    ParentBackground = False
    TabOrder = 2
    object lblVerdict: TLabel
      Left = 18
      Top = 18
      Width = 324
      Height = 66
      Align = alTop
      Alignment = taLeftJustify
      AutoSize = False
      Caption = #31561#24453#25805#20316
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210688
      Font.Height = -24
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
      WordWrap = True
      ExplicitWidth = 300
    end
    object lblSub: TLabel
      Left = 18
      Top = 96
      Width = 324
      Height = 72
      Align = alTop
      AutoSize = False
      Caption = #28857#12300#9312' '#24314#36134#21457#21345#12301#28748' 12 '#24352#21517#29255#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
      ExplicitWidth = 300
    end
    object mmoDetail: TMemo
      Left = 18
      Top = 178
      Width = 324
      Height = 321
      Align = alClient
      AlignWithMargins = True
      BorderStyle = bsNone
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210752
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      WordWrap = True
      TabOrder = 0
    end
  end
  object sgRows: TStringGrid
    Left = 12
    Top = 196
    Width = 636
    Height = 505
    Align = alClient
    AlignWithMargins = True
    ColCount = 6
    ColWidths = (
      42
      122
      148
      114
      132
      108)
    DefaultRowHeight = 24
    FixedCols = 0
    RowCount = 2
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -16
    Font.Name = 'Microsoft YaHei UI'
    Font.Style = []
    Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goColSizing, goRangeSelect, goRowSelect]
    ParentFont = False
    TabOrder = 3
    OnSelectCell = On_Pick
  end
  object pnlEmpty: TPanel
    Left = 24
    Top = 208
    Width = 612
    Height = 481
    Align = alClient
    AlignWithMargins = True
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 4
    object lblEmpty: TLabel
      Left = 0
      Top = 0
      Width = 612
      Height = 481
      Align = alClient
      Alignment = taCenter
      AutoSize = False
      Caption = #36824#27809#26377#21517#29255#65292#28857#12300#9312' '#24314#36134#21457#21345#12301
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 8421504
      Font.Height = -21
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
      WordWrap = True
    end
  end
end
