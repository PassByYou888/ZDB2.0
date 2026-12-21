object MergeForm: TMergeForm
  Left = 0
  Top = 0
  Caption = #37325#22797#23458#25143#21512#24182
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
      Caption = #37325#22797#23458#25143#21512#24182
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
      Caption = #21516#19968#20010#20154#34987#24405#20102#19977#36941#65306#22823#23567#20889#12289#31354#26684#12289#27178#32447#12289#20840#35282#25968#23383#37117#19981#19968#26679#65292#25253#34920#37324#23601#25104#20102#19977#20010#20154#12290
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
      Caption = #24590#20040#29992#65306#9312' '#36733#20837#31034#20363#23458#25143#12288#9313' '#25214#20986#37325#22797#12288#9314' '#21512#24182#37325#22797#12290#21512#24182#21482#25226#37325#22797#34892#25351#21521#20027#35760#24405#65292#19981#21024#38500#20219#20309#19968#34892#12290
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
      Width = 170
      Height = 38
      Caption = #9312' '#36733#20837#31034#20363#23458#25143
      TabOrder = 0
      OnClick = On_Seed
    end
    object btnFind: TButton
      Left = 206
      Top = 10
      Width = 170
      Height = 38
      Caption = #9313' '#25214#20986#37325#22797
      TabOrder = 1
      OnClick = On_Find
    end
    object btnMerge: TButton
      Left = 388
      Top = 10
      Width = 180
      Height = 38
      Caption = #9314' '#21512#24182#37325#22797
      Default = True
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 2
      OnClick = On_Merge
    end
    object lblHint: TLabel
      Left = 588
      Top = 18
      Width = 400
      Height = 22
      Anchors = [akTop, akRight]
      AutoSize = False
      Caption = #34987#21512#24182#30340#34892#19981#21024#65292#21482#25913#25351#21521#20027#35760#24405#12290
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
    Left = 660
    Top = 184
    Width = 360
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
      Caption = #28857#12300#9312' '#36733#20837#31034#20363#23458#25143#12301#65292#20877#28857#12300#9313' '#25214#20986#37325#22797#12301#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
      ExplicitWidth = 300
    end
    object mmoGroups: TMemo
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
    ColCount = 5
    ColWidths = (
      52
      200
      132
      96
      88)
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
      Caption = #36824#27809#26377#23458#25143#65292#28857#12300#9312' '#36733#20837#31034#20363#23458#25143#12301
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
